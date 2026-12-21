import 'dart:async';

import 'package:path/path.dart' as p;

import '../index/caption_codec.dart';
import '../index/entry_names.dart';
import '../index/index_exceptions.dart';
import '../index/index_models.dart';
import '../index/index_repositories.dart';
import 'transfer_models.dart';
import 'transfer_ports.dart';
import 'transfer_repository.dart';

/// Queue, scheduler and state machine for uploads and downloads.
///
/// * At most [maxConcurrent] transfers run at once; the rest wait in the
///   database (oldest first).
/// * The same upload/download cannot be queued twice (database-enforced).
/// * Files are never loaded into memory here: uploads are streamed from disk
///   by TDLib, downloads are copied with the OS file copy.
/// * A download is written to `<name>.part` and renamed only when complete, so
///   a half-copied file never looks finished.
/// * Network-type failures are retried automatically up to [maxAutoRetries]
///   times; everything else waits for the user.
/// * After a restart nothing is assumed: queued/running transfers become
///   `interrupted` ([recover]) and are re-run only when the user retries.
class TransferManager {
  TransferManager({
    required TransferRepository transfers,
    required FileRepository files,
    required FolderRepository folders,
    required TransferBackend backend,
    required LocalFileSystem fileSystem,
    required Future<int?> Function() storageChatId,
    int maxConcurrent = 2,
    this.maxAutoRetries = 2,
    this.progressInterval = const Duration(milliseconds: 400),
    Future<void> Function(Duration)? delay,
  }) : _transfers = transfers,
       _files = files,
       _folders = folders,
       _backend = backend,
       _fs = fileSystem,
       _storageChatId = storageChatId,
       _delay = delay ?? Future<void>.delayed,
       _maxConcurrent = maxConcurrent.clamp(minParallel, maxParallel);

  static const minParallel = 1;
  static const maxParallel = 4;

  int _maxConcurrent;
  bool _paused = false;
  bool _networkHold = false;

  /// Held back because "Wi-Fi only" is on and there is no Wi-Fi.
  bool get networkHold => _networkHold;

  set networkHold(bool value) {
    if (_networkHold == value) return;
    _networkHold = value;
    if (!value) unawaited(_pump());
  }

  bool get _blocked => _paused || _networkHold;

  /// How many transfers may run at the same time (1 to 4).
  int get maxConcurrent => _maxConcurrent;

  set maxConcurrent(int value) {
    _maxConcurrent = value.clamp(minParallel, maxParallel);
    unawaited(_pump());
  }

  /// While paused no queued transfer is started. Transfers that already run
  /// continue; they are not interrupted.
  bool get paused => _paused;

  set paused(bool value) {
    if (_paused == value) return;
    _paused = value;
    if (!value) unawaited(_pump());
  }

  final int maxAutoRetries;
  final Duration progressInterval;

  final TransferRepository _transfers;
  final FileRepository _files;
  final FolderRepository _folders;
  final TransferBackend _backend;
  final LocalFileSystem _fs;
  final Future<int?> Function() _storageChatId;
  final Future<void> Function(Duration) _delay;

  final _changes = StreamController<Transfer>.broadcast();
  final _active = <String, _ActiveRun>{};
  var _pumping = false;
  var _pumpAgain = false;
  var _disposed = false;

  /// Every state change of every transfer.
  Stream<Transfer> get changes => _changes.stream;

  int get runningCount => _active.length;

  Future<List<Transfer>> list() => _transfers.all();

  /// Call once at start-up, before anything is queued.
  Future<int> recover() => _transfers.interruptActive();

  // ------------------------------------------------------------ enqueueing

  Future<Transfer> enqueueUpload(String path, {String? folderId}) async {
    final chat = await _storageChatId();
    if (chat == null) {
      throw const TransferRejected(TransferRejection.storageNotReady);
    }
    final size = await _fs.length(path);
    if (size < 0) throw const TransferRejected(TransferRejection.sourceMissing);
    if (size == 0) throw const TransferRejected(TransferRejection.sourceEmpty);
    if (folderId != null && await _folders.get(folderId) == null) {
      throw const TransferRejected(TransferRejection.notFound);
    }
    final transfer = await _transfers.create(
      NewTransfer(
        kind: TransferKind.upload,
        localPath: path,
        displayName: p.basename(path),
        folderId: folderId,
        fileId: null,
        totalBytes: size,
        dedupeKey: 'up|$path|${folderId ?? ''}',
      ),
    );
    _emit(transfer);
    unawaited(_pump());
    return transfer;
  }

  Future<Transfer> enqueueDownload(
    String fileId, {
    required String directory,
  }) async {
    final file = await _files.get(fileId);
    if (file == null) throw const TransferRejected(TransferRejection.notFound);
    if (file.state != FileState.present) {
      throw const TransferRejected(TransferRejection.notDownloadable);
    }
    final transfer = await _transfers.create(
      NewTransfer(
        kind: TransferKind.download,
        localPath: p.join(directory, file.name),
        displayName: file.name,
        folderId: null,
        fileId: file.id,
        totalBytes: file.size,
        dedupeKey: 'down|${file.id}',
      ),
    );
    _emit(transfer);
    unawaited(_pump());
    return transfer;
  }

  // -------------------------------------------------------------- controls

  /// Stops a queued or running transfer. A transfer that already succeeded is
  /// left alone.
  Future<void> cancel(String id) async {
    final run = _active[id];
    if (run != null) {
      run.cancelRequested = true;
      await run.handle?.cancel();
      return;
    }
    final t = await _transfers.get(id);
    if (t != null && t.state == TransferState.queued) {
      _emit(await _transfers.setState(id, TransferState.cancelled));
    }
  }

  /// Queues a failed, cancelled or interrupted transfer again.
  Future<Transfer> retry(String id) async {
    final t = await _transfers.get(id);
    if (t == null) throw const NotFoundException('Transfer does not exist.');
    if (!t.state.isRetryable) return t;
    final queued = await _transfers.requeue(id);
    _emit(queued);
    unawaited(_pump());
    return queued;
  }

  Future<void> clearFinished() async {
    await _transfers.clearFinished();
  }

  Future<void> dispose() async {
    _disposed = true;
    await _changes.close();
  }

  // ------------------------------------------------------------- scheduler

  void _emit(Transfer t) {
    if (!_changes.isClosed) _changes.add(t);
  }

  Future<void> _pump() async {
    if (_pumping) {
      _pumpAgain = true;
      return;
    }
    _pumping = true;
    try {
      do {
        _pumpAgain = false;
        if (_disposed || _blocked) return;
        for (final t in await _transfers.queued()) {
          if (_blocked || _active.length >= maxConcurrent) break;
          if (_active.containsKey(t.id)) continue;
          final run = _ActiveRun();
          _active[t.id] = run;
          unawaited(_run(t, run));
        }
      } while (_pumpAgain);
    } finally {
      _pumping = false;
    }
  }

  Future<void> _run(Transfer queued, _ActiveRun run) async {
    final id = queued.id;
    try {
      var current = await _transfers.setState(id, TransferState.running);
      _emit(current);
      if (run.cancelRequested) {
        _emit(await _transfers.setState(id, TransferState.cancelled));
        return;
      }
      try {
        if (current.kind == TransferKind.upload) {
          current = await _runUpload(current, run);
        } else {
          current = await _runDownload(current, run);
        }
        _emit(current);
      } on TransferCancelled {
        _emit(await _transfers.setState(id, TransferState.cancelled));
      } on TransferFailure catch (f) {
        if (run.cancelRequested) {
          _emit(await _transfers.setState(id, TransferState.cancelled));
        } else if (f.autoRetryable && current.attempt <= maxAutoRetries) {
          await _retryLater(current, f, run);
        } else {
          _emit(
            await _transfers.setState(
              id,
              TransferState.failed,
              failureKind: f.kind,
              failureMessage: f.message,
            ),
          );
        }
      } on Object catch (e) {
        _emit(
          await _transfers.setState(
            id,
            run.cancelRequested
                ? TransferState.cancelled
                : TransferState.failed,
            failureKind: run.cancelRequested
                ? null
                : TransferFailureKind.unknown,
            failureMessage: e.runtimeType.toString(),
          ),
        );
      }
    } on Object {
      // The database itself failed (for example it was closed on sign-out).
      // Nothing more can be recorded.
    } finally {
      _active.remove(id);
      unawaited(_pump());
    }
  }

  Future<void> _retryLater(
    Transfer t,
    TransferFailure f,
    _ActiveRun run,
  ) async {
    final wait = f.retryAfter ?? Duration(seconds: 2 << t.attempt);
    // Keep the slot honestly "running" while we wait, so the UI shows activity.
    await _delay(wait);
    if (_disposed) return;
    if (run.cancelRequested) {
      _emit(await _transfers.setState(t.id, TransferState.cancelled));
      return;
    }
    final queued = await _transfers.requeue(t.id);
    _emit(queued);
  }

  // --------------------------------------------------------------- uploads

  Future<Transfer> _runUpload(Transfer t, _ActiveRun run) async {
    final chat = await _storageChatId();
    if (chat == null) {
      throw const TransferFailure(
        TransferFailureKind.rejected,
        'Storage channel is not set up.',
      );
    }
    final size = await _fs.length(t.localPath);
    if (size <= 0) {
      throw const TransferFailure(
        TransferFailureKind.localFile,
        'Source file is missing or empty.',
      );
    }
    final segments = t.folderId == null
        ? <String>[]
        : (await _folders.pathOf(t.folderId!)) ?? <String>[];
    final handle = _backend.startUpload(
      UploadRequest(
        chatId: chat,
        path: t.localPath,
        caption: _captionFor(segments),
      ),
    );
    run.handle = handle;
    final remote = await _await(t, run, handle, size);

    // Telegram has the file: record it, even if the user cancelled just now.
    var record = await _files.byRemote(remote.key);
    if (record == null) {
      var folderId = t.folderId;
      if (folderId != null && await _folders.get(folderId) == null) {
        folderId = null; // folder removed while uploading
      }
      final taken = (await _files.list(
        folderId,
      )).map((f) => f.name.toLowerCase()).toSet();
      var base = t.displayName;
      try {
        base = validateEntryName(base);
      } on InvalidNameException {
        base = 'file-${remote.key.messageId}';
      }
      record = await _files.insert(
        NewFile(
          folderId: folderId,
          name: uniqueName(base, (c) => taken.contains(c.toLowerCase())),
          size: remote.size > 0 ? remote.size : size,
          mimeType: remote.mimeType,
          remote: remote.key,
          remoteUniqueId: remote.uniqueId,
        ),
      );
    }
    await _transfers.setFile(t.id, record.id);
    await _transfers.setProgress(t.id, size, totalBytes: size);
    return _transfers.setState(t.id, TransferState.succeeded);
  }

  // ------------------------------------------------------------- downloads

  Future<Transfer> _runDownload(Transfer t, _ActiveRun run) async {
    final fileId = t.fileId;
    final file = fileId == null ? null : await _files.get(fileId);
    if (file == null) {
      throw const TransferFailure(
        TransferFailureKind.remoteMissing,
        'File record no longer exists.',
      );
    }
    final handle = _backend.startDownload(file.remote, expectedSize: file.size);
    run.handle = handle;
    final cachePath = await _await(t, run, handle, file.size);

    final dest = await _fs.uniquePath(p.dirname(t.localPath), file.name);
    final part = '$dest.part';
    try {
      await _fs.ensureParent(dest);
      await _fs.copy(cachePath, part);
      await _fs.rename(part, dest);
    } on Object catch (e) {
      await _safeDelete(part);
      if (e is TransferFailure) rethrow;
      throw TransferFailure(
        TransferFailureKind.storage,
        e.runtimeType.toString(),
      );
    }
    try {
      await _backend.releaseDownload(file.remote);
    } on Object {
      // Only a cache clean-up; the user's copy is safe.
    }
    await _transfers.setLocalPath(t.id, dest);
    await _transfers.setProgress(t.id, file.size, totalBytes: file.size);
    return _transfers.setState(t.id, TransferState.succeeded);
  }

  Future<void> _safeDelete(String path) async {
    try {
      await _fs.delete(path);
    } on Object {
      // best effort
    }
  }

  // --------------------------------------------------------------- helpers

  /// Telegram limits captions (1024 characters for regular accounts). A path
  /// too deep to fit is simply not recorded; the file is then unfiled after a
  /// reinstall but still uploads.
  String _captionFor(List<String> segments) {
    final caption = encodeCaption(segments);
    return caption.length <= 1000 ? caption : '';
  }

  /// Waits for [handle], persisting throttled progress.
  Future<R> _await<R>(
    Transfer t,
    _ActiveRun run,
    TransferHandle<R> handle,
    int fallbackTotal,
  ) async {
    final clock = Stopwatch()..start();
    var lastWrite = -progressInterval.inMilliseconds;
    final sub = handle.progress.listen((event) {
      if (run.progressClosed) return;
      final now = clock.elapsedMilliseconds;
      if (progressInterval != Duration.zero &&
          now - lastWrite < progressInterval.inMilliseconds) {
        return;
      }
      lastWrite = now;
      final total = event.total > 0 ? event.total : fallbackTotal;
      unawaited(
        _transfers
            .setProgress(t.id, event.done, totalBytes: total)
            .then((u) {
              if (!run.progressClosed) _emit(u);
            })
            .catchError((Object _) {}),
      );
    });
    try {
      return await handle.result;
    } finally {
      run.progressClosed = true;
      await sub.cancel();
    }
  }
}

class _ActiveRun {
  TransferHandle<Object?>? handle;
  var cancelRequested = false;

  /// Set when the transfer stopped reporting progress, so a late write cannot
  /// re-announce an outdated state.
  var progressClosed = false;
}
