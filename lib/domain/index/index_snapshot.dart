import 'dart:convert';

import 'entry_names.dart';
import 'index_exceptions.dart';
import 'index_models.dart';
import 'index_repositories.dart';

/// A portable copy of the user's folder layout.
///
/// It holds names and Telegram message ids only: no session, credentials or
/// file contents. Names are still private data, so store the export like any
/// personal document.
///
/// Recovery model: after a reinstall, reconcile first (this recreates file
/// records from Telegram, using caption paths where present), then import the
/// snapshot to restore the layout the user had arranged locally.
final class IndexSnapshot {
  const IndexSnapshot({
    required this.createdAt,
    required this.folders,
    required this.files,
  });

  static const int formatVersion = 1;
  static const int _maxEntries = 1000000;

  final DateTime createdAt;

  /// Folder paths such as `/Docs/Work`, including empty folders.
  final List<String> folders;
  final List<SnapshotFile> files;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'format': 'cloudora-index',
    'version': formatVersion,
    'created_at': createdAt.toUtc().toIso8601String(),
    'folders': folders,
    'files': files.map((f) => f.toJson()).toList(),
  };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Parses and validates [source]. Throws [IndexFormatException].
  static IndexSnapshot decode(String source) {
    final Object? root;
    try {
      root = jsonDecode(source);
    } on FormatException {
      throw const IndexFormatException('The file is not valid JSON.');
    }
    if (root is! Map || root['format'] != 'cloudora-index') {
      throw const IndexFormatException('Not a Cloudora index export.');
    }
    final version = root['version'];
    if (version is! int) {
      throw const IndexFormatException('Missing format version.');
    }
    if (version > formatVersion) {
      throw IndexFormatException(
        'Export version $version is newer than this app understands.',
      );
    }
    final created = DateTime.tryParse('${root['created_at']}');
    final rawFolders = root['folders'];
    final rawFiles = root['files'];
    if (created == null || rawFolders is! List || rawFiles is! List) {
      throw const IndexFormatException('The export is incomplete.');
    }
    if (rawFolders.length > _maxEntries || rawFiles.length > _maxEntries) {
      throw const IndexFormatException('The export is too large.');
    }
    final folders = <String>[];
    for (final f in rawFolders) {
      if (f is! String || splitFolderPath(f) == null) {
        throw const IndexFormatException('A folder path is invalid.');
      }
      folders.add(f);
    }
    final files = <SnapshotFile>[];
    for (final f in rawFiles) {
      if (f is! Map) {
        throw const IndexFormatException('A file entry is invalid.');
      }
      files.add(SnapshotFile.fromJson(f));
    }
    return IndexSnapshot(createdAt: created, folders: folders, files: files);
  }
}

final class SnapshotFile {
  const SnapshotFile({
    required this.chatId,
    required this.messageId,
    required this.folderPath,
    required this.name,
    required this.trashed,
  });

  factory SnapshotFile.fromJson(Map<dynamic, dynamic> json) {
    final chat = json['chat_id'];
    final message = json['message_id'];
    final path = json['folder'];
    final name = json['name'];
    final trashed = json['trashed'] ?? false;
    if (chat is! int ||
        message is! int ||
        path is! String ||
        name is! String ||
        trashed is! bool ||
        splitFolderPath(path) == null) {
      throw const IndexFormatException('A file entry is invalid.');
    }
    try {
      validateEntryName(name);
    } on InvalidNameException {
      throw const IndexFormatException('A file name is invalid.');
    }
    return SnapshotFile(
      chatId: chat,
      messageId: message,
      folderPath: path,
      name: name,
      trashed: trashed,
    );
  }

  final int chatId;
  final int messageId;
  final String folderPath;
  final String name;
  final bool trashed;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'chat_id': chatId,
    'message_id': messageId,
    'folder': folderPath,
    'name': name,
    'trashed': trashed,
  };
}

/// Result of importing a snapshot.
final class ImportReport {
  const ImportReport({
    required this.foldersEnsured,
    required this.filesPlaced,
    required this.filesUnmatched,
    required this.nameConflicts,
  });

  final int foldersEnsured;
  final int filesPlaced;

  /// Entries whose Telegram message is not in the index yet (reconcile first).
  final int filesUnmatched;

  /// Files placed under a different name because the wanted one was taken.
  final int nameConflicts;
}

/// Export and import of the folder layout. Local only.
class IndexSnapshotService {
  IndexSnapshotService({
    required FolderRepository folders,
    required FileRepository files,
    DateTime Function()? clock,
  }) : _folders = folders,
       _files = files,
       _clock = clock ?? DateTime.now;

  final FolderRepository _folders;
  final FileRepository _files;
  final DateTime Function() _clock;

  Future<IndexSnapshot> export() async {
    final folderPaths = <String>[];
    for (final folder in await _folders.all()) {
      final path = await _folders.pathOf(folder.id);
      if (path != null) folderPaths.add(joinFolderPath(path));
    }
    final files = <SnapshotFile>[];
    for (final f in await _files.all()) {
      final folderId = f.isTrashed ? null : f.folderId;
      final path = folderId == null
          ? <String>[]
          : await _folders.pathOf(folderId);
      files.add(
        SnapshotFile(
          chatId: f.remote.chatId,
          messageId: f.remote.messageId,
          folderPath: joinFolderPath(path ?? const <String>[]),
          name: f.name,
          trashed: f.isTrashed,
        ),
      );
    }
    return IndexSnapshot(
      createdAt: _clock(),
      folders: folderPaths,
      files: files,
    );
  }

  /// Applies [snapshot]: creates missing folders, then moves and renames
  /// matching file records into place. Never creates, deletes or changes a
  /// Telegram message.
  Future<ImportReport> import(IndexSnapshot snapshot) async {
    var ensured = 0;
    for (final path in snapshot.folders) {
      await _folders.ensurePath(splitFolderPath(path)!);
      ensured++;
    }
    var placed = 0;
    var unmatched = 0;
    var conflicts = 0;
    for (final entry in snapshot.files) {
      final record = await _files.byRemote(
        RemoteKey(entry.chatId, entry.messageId),
      );
      if (record == null) {
        unmatched++;
        continue;
      }
      if (entry.trashed) {
        await _files.trash(record.id);
        placed++;
        continue;
      }
      final folderId = await _folders.ensurePath(
        splitFolderPath(entry.folderPath)!,
      );
      var current = record;
      if (current.isTrashed) current = await _files.restore(current.id);
      final siblings = (await _files.list(folderId))
          .where((f) => f.id != current.id)
          .map((f) => f.name.toLowerCase())
          .toSet();
      final wanted = uniqueName(
        entry.name,
        (c) => siblings.contains(c.toLowerCase()),
      );
      if (wanted != entry.name) conflicts++;
      current = await _place(current, folderId, wanted);
      placed++;
    }
    return ImportReport(
      foldersEnsured: ensured,
      filesPlaced: placed,
      filesUnmatched: unmatched,
      nameConflicts: conflicts,
    );
  }

  Future<bool> _free(String? folderId, String name, String exceptId) async {
    final lower = name.toLowerCase();
    final list = await _files.list(folderId);
    return !list.any((f) => f.id != exceptId && f.name.toLowerCase() == lower);
  }

  /// Moves/renames [file] to ([folderId], [wanted]) without ever tripping the
  /// unique-name rule in an intermediate step.
  Future<FileRecord> _place(
    FileRecord file,
    String? folderId,
    String wanted,
  ) async {
    var current = file;
    if (current.folderId == folderId) {
      if (current.name != wanted) {
        current = await _files.rename(current.id, wanted);
      }
      return current;
    }
    if (await _free(folderId, current.name, current.id)) {
      current = await _files.move(current.id, folderId: folderId);
    } else if (await _free(current.folderId, wanted, current.id)) {
      current = await _files.rename(current.id, wanted);
      current = await _files.move(current.id, folderId: folderId);
    } else {
      // Park under a name that is free in both folders, move, then rename.
      final taken = <String>{};
      for (final f in await _files.list(current.folderId)) {
        taken.add(f.name.toLowerCase());
      }
      for (final f in await _files.list(folderId)) {
        taken.add(f.name.toLowerCase());
      }
      final temp = uniqueName(wanted, (c) => taken.contains(c.toLowerCase()));
      current = await _files.rename(current.id, temp);
      current = await _files.move(current.id, folderId: folderId);
    }
    if (current.name != wanted) {
      current = await _files.rename(current.id, wanted);
    }
    return current;
  }
}
