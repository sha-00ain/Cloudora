import 'package:cloudora/domain/transfers/transfer_models.dart';
import 'package:cloudora/domain/transfers/transfer_summary.dart';
import 'package:flutter_test/flutter_test.dart';

Transfer _t(TransferState s, {int done = 0, int total = 0}) => Transfer(
  id: '${s.name}$done$total',
  kind: TransferKind.upload,
  state: s,
  localPath: '/x',
  displayName: 'x',
  folderId: null,
  fileId: null,
  totalBytes: total,
  doneBytes: done,
  attempt: 0,
  failureKind: null,
  failureMessage: '',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  test('counts by state; cancelled and succeeded are not counted', () {
    final s = TransferSummary.of([
      _t(TransferState.running, done: 5, total: 10),
      _t(TransferState.running, done: 1, total: 20),
      _t(TransferState.queued),
      _t(TransferState.failed),
      _t(TransferState.interrupted),
      _t(TransferState.cancelled),
      _t(TransferState.succeeded),
    ]);
    expect(s.running, 2);
    expect(s.queued, 1);
    expect(s.failed, 2);
    expect(s.active, 3);
    expect(s.doneBytes, 6);
    expect(s.totalBytes, 30);
    expect(s.isIdle, isFalse);
  });

  test('idle when nothing is active or failed', () {
    expect(TransferSummary.of(const []).isIdle, isTrue);
    expect(
      TransferSummary.of([
        _t(TransferState.succeeded),
        _t(TransferState.cancelled),
      ]).isIdle,
      isTrue,
    );
  });
}
