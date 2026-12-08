import 'dart:convert';

import 'index_models.dart';
import 'index_reconciler.dart';
import 'index_repositories.dart';

/// What kind of chat an import source is.
enum ImportKind { savedMessages, person, group, channel }

/// A chat the user chose to read files from.
final class ImportSource {
  const ImportSource({
    required this.chatId,
    required this.title,
    this.kind = ImportKind.channel,
  });

  final int chatId;
  final String title;
  final ImportKind kind;

  Map<String, Object?> toJson() => {
    'chat': chatId,
    'title': title,
    'kind': kind.name,
  };

  static ImportSource? fromJson(Object? json) {
    if (json is! Map) return null;
    final chat = json['chat'];
    final title = json['title'];
    if (chat is! int || title is! String) return null;
    final kind = ImportKind.values.asNameMap()[json['kind']];
    return ImportSource(
      chatId: chat,
      title: title,
      kind: kind ?? ImportKind.channel,
    );
  }
}

/// Reads the document messages of any chat the user can open. Read-only.
abstract interface class ChatFileSource {
  /// Chats that can be imported from (the Cloudora storage chat is left out).
  Future<List<ImportSource>> candidates();

  Future<RemoteListing> listDocuments(
    int chatId, {
    void Function(int found)? onProgress,
  });
}

/// Result of scanning one source.
final class ImportReport {
  const ImportReport({
    required this.source,
    this.added = 0,
    this.markedMissing = 0,
    this.failed = false,
    this.incomplete = false,
  });

  final ImportSource source;
  final int added;
  final int markedMissing;

  /// The chat could not be read (left the channel, no network...).
  final bool failed;

  /// Telegram's listing stopped early; nothing was marked missing.
  final bool incomplete;
}

/// Brings files from other Telegram chats (channels, groups, Saved Messages)
/// into the Drive as read-only references.
///
/// * Files are placed under `Imported / <chat title>`; the chat's messages are
///   never changed, copied or deleted.
/// * Removing a source forgets its local rows only.
/// * The trash service never deletes Telegram messages outside the storage
///   chat, so "delete" on an imported file only removes it from the Drive.
class ImportService {
  ImportService({
    required IndexMetaStore meta,
    required ChatFileSource chats,
    required IndexReconciler reconciler,
    required FileRepository files,
    required Future<int?> Function() storageChatId,
    this.rootFolderName = 'Imported',
  }) : _meta = meta,
       _chats = chats,
       _reconciler = reconciler,
       _files = files,
       _storageChatId = storageChatId;

  static const metaKey = 'import_sources';

  final IndexMetaStore _meta;
  final ChatFileSource _chats;
  final IndexReconciler _reconciler;
  final FileRepository _files;
  final Future<int?> Function() _storageChatId;
  final String rootFolderName;

  Future<List<ImportSource>> sources() async {
    final raw = await _meta.read(metaKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final e in decoded)
          if (ImportSource.fromJson(e) case final s?) s,
      ];
    } on FormatException {
      return const [];
    }
  }

  Future<List<ImportSource>> candidates() async {
    final taken = {for (final s in await sources()) s.chatId};
    return [
      for (final c in await _chats.candidates())
        if (!taken.contains(c.chatId)) c,
    ];
  }

  Future<void> _save(List<ImportSource> list) => _meta.write(
    metaKey,
    jsonEncode([for (final s in list) s.toJson()]),
  );

  /// Adds [source] and reads its files. The storage chat itself is refused.
  Future<ImportReport> add(ImportSource source) async {
    if (source.chatId == await _storageChatId()) {
      throw ArgumentError('The storage chat is already the Drive.');
    }
    final list = await sources();
    if (!list.any((s) => s.chatId == source.chatId)) {
      await _save([...list, source]);
    }
    return scan(source);
  }

  /// Stops importing from [chatId] and removes its files from the Drive's
  /// index. Nothing on Telegram changes. Returns how many rows were removed.
  Future<int> remove(int chatId) async {
    await _save([
      for (final s in await sources())
        if (s.chatId != chatId) s,
    ]);
    var n = 0;
    for (final f in await _files.all()) {
      if (f.remote.chatId == chatId) {
        await _files.forget(f.id);
        n++;
      }
    }
    return n;
  }

  Future<ImportReport> scan(
    ImportSource source, {
    void Function(int found)? onProgress,
  }) async {
    try {
      final listing = await _chats.listDocuments(
        source.chatId,
        onProgress: onProgress,
      );
      final report = await _reconciler.reconcile(
        listing,
        defaultPath: [rootFolderName, _folderName(source.title)],
        useCaptionPath: false,
      );
      return ImportReport(
        source: source,
        added: report.added,
        markedMissing: report.markedMissing,
        incomplete: report.skippedMissingCheck,
      );
    } on Object {
      return ImportReport(source: source, failed: true);
    }
  }

  /// Re-reads every source (the "channel monitoring": run on each refresh).
  Future<List<ImportReport>> scanAll() async => [
    for (final s in await sources()) await scan(s),
  ];

  /// A chat title as a folder name (no path separators, never empty).
  static String _folderName(String title) {
    var cleaned = title
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.length > 80) cleaned = cleaned.substring(0, 80).trim();
    cleaned = cleaned.replaceAll(RegExp(r'[. ]+$'), '');
    return cleaned.isEmpty ? 'Chat' : cleaned;
  }
}
