import 'dart:io';

import '../transfers/transfer_models.dart';
import 'backup_models.dart';

/// Looks through the chosen folders and queues new or changed files for upload
/// into `Backups/<folder name>/...` in the Drive. It never deletes anything,
/// neither locally nor in Telegram.
class BackupService {
  BackupService({
    required this.store,
    required this.ensureFolder,
    required this.enqueue,
    DateTime Function()? clock,
    this.minAge = const Duration(seconds: 30),
  }) : _clock = clock ?? DateTime.now;

  final BackupStore store;

  /// Creates (if needed) the Drive folder for [segments]; returns its id.
  final Future<String?> Function(List<String> segments) ensureFolder;

  /// Queues one upload.
  final Future<void> Function(String path, String? folderId) enqueue;

  /// Files modified more recently than this are skipped (still being written).
  final Duration minAge;
  final DateTime Function() _clock;

  static String baseName(String path) {
    final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
    return parts.isEmpty ? 'folder' : parts.last;
  }

  /// The ledger key of one file. Shared with the Gallery so "backed up"
  /// means the same thing in both places.
  static String keyFor({
    required String path,
    required int size,
    required int modifiedMillis,
  }) => '${path.replaceAll('\n', ' ')}|$size|$modifiedMillis';

  /// Queues the given files now (the Gallery's "Back up" button), whether or
  /// not automatic backup is on. Files go to `Backups/<folder name>`.
  /// Returns how many were queued. Nothing is deleted anywhere.
  Future<int> backUpFiles(
    Iterable<({String path, String folder, String key})> files,
  ) async {
    final fresh = <String>[];
    for (final f in files) {
      try {
        final folderId = await ensureFolder(['Backups', f.folder]);
        await enqueue(f.path, folderId);
        fresh.add(f.key);
      } on DuplicateTransferException {
        fresh.add(f.key); // already waiting in the queue
      } on Object {
        // left out of the ledger so it can be tried again
      }
    }
    if (fresh.isNotEmpty) await store.addDone(fresh);
    return fresh.length;
  }

  Future<BackupReport> scan() async {
    final config = await store.loadConfig();
    if (!config.enabled || config.folders.isEmpty) return BackupReport.idle;
    final done = await store.loadDone();
    final fresh = <String>[];
    var queued = 0;
    var already = 0;
    var failed = 0;
    var missing = 0;
    final now = _clock();

    for (final root in config.folders) {
      final dir = Directory(root);
      if (!await dir.exists()) {
        missing++;
        continue;
      }
      final top = baseName(root);
      final prefix = dir.absolute.path;
      try {
        await for (final entity in dir.list(
          recursive: true,
          followLinks: false,
        )) {
          if (entity is! File) continue;
          final relative = entity.absolute.path
              .substring(prefix.length)
              .split(RegExp(r'[\\/]'))
              .where((p) => p.isNotEmpty)
              .toList();
          if (relative.isEmpty || relative.any((p) => p.startsWith('.'))) {
            continue;
          }
          final FileStat stat;
          try {
            stat = await entity.stat();
          } on FileSystemException {
            failed++;
            continue;
          }
          if (stat.size == 0 || now.difference(stat.modified) < minAge) {
            continue;
          }
          final key = keyFor(
            path: entity.path,
            size: stat.size,
            modifiedMillis: stat.modified.millisecondsSinceEpoch,
          );
          if (done.contains(key)) {
            already++;
            continue;
          }
          try {
            final folderId = await ensureFolder([
              'Backups',
              top,
              ...relative.sublist(0, relative.length - 1),
            ]);
            await enqueue(entity.path, folderId);
            fresh.add(key);
            queued++;
          } on DuplicateTransferException {
            // Already waiting in the queue; try again on the next scan.
          } on Object {
            failed++;
          }
        }
      } on FileSystemException {
        missing++;
      }
    }
    if (fresh.isNotEmpty) await store.addDone(fresh);
    return BackupReport(
      queued: queued,
      alreadyDone: already,
      failed: failed,
      missingFolders: missing,
      finishedAt: _clock(),
    );
  }
}
