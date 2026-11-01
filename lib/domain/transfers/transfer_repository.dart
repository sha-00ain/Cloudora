import 'transfer_models.dart';

abstract interface class TransferRepository {
  /// Throws [DuplicateTransferException] when an active transfer with the same
  /// dedupe key exists.
  Future<Transfer> create(NewTransfer transfer);

  Future<Transfer?> get(String id);

  /// Newest first.
  Future<List<Transfer>> all();

  /// Queued transfers, oldest first.
  Future<List<Transfer>> queued();

  Future<Transfer> setState(
    String id,
    TransferState state, {
    TransferFailureKind? failureKind,
    String failureMessage = '',
  });

  Future<Transfer> setProgress(String id, int doneBytes, {int? totalBytes});

  Future<Transfer> setFile(String id, String fileId);

  /// Records the final destination of a download.
  Future<Transfer> setLocalPath(String id, String path);

  /// Back to `queued` for another attempt (attempt + 1, progress reset).
  /// Throws [DuplicateTransferException] if an equal one is active.
  Future<Transfer> requeue(String id);

  /// Queued or running -> interrupted. Returns how many changed.
  Future<int> interruptActive();

  /// Removes finished (non-active) transfers.
  Future<int> clearFinished();
}
