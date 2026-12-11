import '../index/index_models.dart';

enum TransferKind { upload, download }

/// Lifecycle of a transfer.
///
/// queued -> running -> succeeded | failed | cancelled
/// A queued/running transfer found after an app restart becomes
/// `interrupted` (the in-memory work is gone); it can be retried.
enum TransferState {
  queued,
  running,
  succeeded,
  failed,
  cancelled,
  interrupted;

  bool get isActive => this == queued || this == running;
  bool get isRetryable =>
      this == failed || this == cancelled || this == interrupted;
  bool get isFinished => !isActive;
}

enum TransferFailureKind {
  /// Connection problem; usually worth retrying.
  network,

  /// Telegram asked us to slow down.
  rateLimited,

  /// Telegram refused the file (size, type, permissions).
  rejected,

  /// The local source file is missing or unreadable.
  localFile,

  /// Not enough disk space or the destination is not writable.
  storage,

  /// The Telegram message is gone (download of a deleted file).
  remoteMissing,

  unknown,
}

/// Thrown by a [TransferBackend] and stored on the transfer.
final class TransferFailure implements Exception {
  const TransferFailure(this.kind, [this.message = '', this.retryAfter]);

  final TransferFailureKind kind;

  /// Short technical text from Telegram or the OS. Never contains secrets.
  final String message;
  final Duration? retryAfter;

  bool get autoRetryable =>
      kind == TransferFailureKind.network ||
      kind == TransferFailureKind.rateLimited;

  @override
  String toString() => 'TransferFailure($kind, $message)';
}

/// The user cancelled; raised by a backend handle.
final class TransferCancelled implements Exception {
  const TransferCancelled();
}

/// A persisted transfer.
final class Transfer {
  const Transfer({
    required this.id,
    required this.kind,
    required this.state,
    required this.localPath,
    required this.displayName,
    required this.folderId,
    required this.fileId,
    required this.totalBytes,
    required this.doneBytes,
    required this.attempt,
    required this.failureKind,
    required this.failureMessage,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final TransferKind kind;
  final TransferState state;

  /// Upload: the source file. Download: the final destination.
  final String localPath;
  final String displayName;

  /// Upload: virtual folder the new file is placed in (null = root).
  final String? folderId;

  /// The index file record: the source of a download, the result of an upload.
  final String? fileId;
  final int totalBytes;
  final int doneBytes;
  final int attempt;
  final TransferFailureKind? failureKind;
  final String failureMessage;
  final DateTime createdAt;
  final DateTime updatedAt;

  double? get fraction =>
      totalBytes > 0 ? (doneBytes / totalBytes).clamp(0.0, 1.0) : null;

  @override
  bool operator ==(Object other) =>
      other is Transfer &&
      other.id == id &&
      other.state == state &&
      other.doneBytes == doneBytes &&
      other.attempt == attempt &&
      other.fileId == fileId;

  @override
  int get hashCode => Object.hash(id, state, doneBytes, attempt, fileId);

  @override
  String toString() => 'Transfer($id, $kind, $state)';
}

final class NewTransfer {
  const NewTransfer({
    required this.kind,
    required this.localPath,
    required this.displayName,
    required this.folderId,
    required this.fileId,
    required this.totalBytes,
    required this.dedupeKey,
  });

  final TransferKind kind;
  final String localPath;
  final String displayName;
  final String? folderId;
  final String? fileId;
  final int totalBytes;

  /// Two active transfers with the same key cannot exist.
  final String dedupeKey;
}

/// Same operation already queued or running.
final class DuplicateTransferException implements Exception {
  const DuplicateTransferException(this.existingId);
  final String existingId;

  @override
  String toString() => 'DuplicateTransferException($existingId)';
}

/// Rejected before queuing (missing file, empty file, file not on Telegram).
enum TransferRejection {
  sourceMissing,
  sourceEmpty,
  notDownloadable,
  notFound,
  storageNotReady,
}

final class TransferRejected implements Exception {
  const TransferRejected(this.reason);
  final TransferRejection reason;

  @override
  String toString() => 'TransferRejected($reason)';
}

/// Byte progress of one running transfer.
final class TransferProgress {
  const TransferProgress(this.done, this.total);
  final int done;
  final int total;
}

/// Everything a backend needs to start an upload.
final class UploadRequest {
  const UploadRequest({
    required this.chatId,
    required this.path,
    required this.caption,
  });

  final int chatId;
  final String path;
  final String caption;
}

/// What the app needs to know after Telegram accepted an upload.
typedef UploadedFile = RemoteFile;
