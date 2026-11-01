import '../index/index_models.dart';
import 'transfer_models.dart';

/// One running upload or download.
abstract interface class TransferHandle<T> {
  /// Byte progress; may be silent for long stretches.
  Stream<TransferProgress> get progress;

  /// Completes with the result, or throws [TransferFailure] /
  /// [TransferCancelled].
  Future<T> get result;

  /// Asks the transfer to stop. Safe to call more than once and after
  /// completion.
  Future<void> cancel();
}

/// Sends files to / fetches files from Telegram. Implemented over TDLib; faked
/// in tests so the manager's state machine is tested without a network.
abstract interface class TransferBackend {
  TransferHandle<UploadedFile> startUpload(UploadRequest request);

  /// Downloads the file of message [key] into a local cache location and
  /// completes with that path. [expectedSize] is only used for progress.
  TransferHandle<String> startDownload(RemoteKey key, {int expectedSize = 0});

  /// Drops Telegram's cached copy after the file was copied away.
  Future<void> releaseDownload(RemoteKey key);
}

/// The few file-system operations the manager needs.
abstract interface class LocalFileSystem {
  Future<bool> exists(String path);

  /// Size in bytes, or -1 when the file does not exist.
  Future<int> length(String path);

  /// Copies [from] to [to] (streamed by the OS, never loaded into memory).
  /// Throws [TransferFailure] with kind `storage` on disk errors.
  Future<void> copy(String from, String to);

  Future<void> rename(String from, String to);
  Future<void> delete(String path);

  /// Creates the parent directory of [path] if needed.
  Future<void> ensureParent(String path);

  /// [directory]/[fileName], or `name (2).ext` when something is already
  /// there. Never returns an existing path.
  Future<String> uniquePath(String directory, String fileName);
}
