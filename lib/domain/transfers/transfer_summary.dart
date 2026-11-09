import 'transfer_models.dart';

/// Counts for the header of the transfers sheet.
final class TransferSummary {
  const TransferSummary({
    required this.running,
    required this.queued,
    required this.failed,
    required this.doneBytes,
    required this.totalBytes,
  });

  factory TransferSummary.of(Iterable<Transfer> transfers) {
    var running = 0, queued = 0, failed = 0, done = 0, total = 0;
    for (final t in transfers) {
      switch (t.state) {
        case TransferState.running:
          running++;
          done += t.doneBytes;
          total += t.totalBytes;
        case TransferState.queued:
          queued++;
        case TransferState.failed || TransferState.interrupted:
          failed++;
        case TransferState.succeeded || TransferState.cancelled:
          break;
      }
    }
    return TransferSummary(
      running: running,
      queued: queued,
      failed: failed,
      doneBytes: done,
      totalBytes: total,
    );
  }

  final int running;
  final int queued;

  /// Failed or interrupted (a cancel by the user is not counted).
  final int failed;

  /// Progress of the running transfers only.
  final int doneBytes;
  final int totalBytes;

  int get active => running + queued;
  bool get isIdle => active == 0 && failed == 0;
}
