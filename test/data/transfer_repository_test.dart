import 'package:cloudora/data/db/sqlite_transfer_repository.dart';
import 'package:cloudora/domain/index/index_exceptions.dart';
import 'package:cloudora/domain/transfers/transfer_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/index_harness.dart';

NewTransfer _up(String path, {String? folder, String? key}) => NewTransfer(
  kind: TransferKind.upload,
  localPath: path,
  displayName: path.split('/').last,
  folderId: folder,
  fileId: null,
  totalBytes: 100,
  dedupeKey: key ?? 'up|$path|${folder ?? ''}',
);

void main() {
  late IndexHarness h;
  late SqliteTransferRepository repo;
  setUp(() {
    h = IndexHarness();
    repo = SqliteTransferRepository(h.db, ids: h.nextId, clock: h.nextTime);
  });
  tearDown(() => h.dispose());

  test('create stores a queued transfer', () async {
    final t = await repo.create(_up('/a/x.bin'));
    expect(t.state, TransferState.queued);
    expect(t.attempt, 1);
    expect(t.doneBytes, 0);
    expect(t.totalBytes, 100);
    expect(t.displayName, 'x.bin');
    expect((await repo.get(t.id))!.localPath, '/a/x.bin');
  });

  test('an active duplicate is refused; a finished one is not', () async {
    final first = await repo.create(_up('/a/x.bin'));
    await expectLater(
      repo.create(_up('/a/x.bin')),
      throwsA(
        isA<DuplicateTransferException>().having(
          (e) => e.existingId,
          'existingId',
          first.id,
        ),
      ),
    );
    await repo.setState(first.id, TransferState.running);
    await expectLater(
      repo.create(_up('/a/x.bin')),
      throwsA(isA<DuplicateTransferException>()),
    );
    await repo.setState(first.id, TransferState.succeeded);
    await repo.create(_up('/a/x.bin'));
  });

  test('queued() is oldest first and only queued', () async {
    final a = await repo.create(_up('/1'));
    final b = await repo.create(_up('/2'));
    final c = await repo.create(_up('/3'));
    await repo.setState(b.id, TransferState.running);
    expect((await repo.queued()).map((t) => t.id), [a.id, c.id]);
    expect((await repo.all()).map((t) => t.id), [c.id, b.id, a.id]);
  });

  test('progress, file link and local path are stored', () async {
    final t = await repo.create(_up('/a/x.bin'));
    await repo.setProgress(t.id, 40, totalBytes: 120);
    await repo.setFile(t.id, 'file-1');
    await repo.setLocalPath(t.id, '/out/x.bin');
    final r = (await repo.get(t.id))!;
    expect((r.doneBytes, r.totalBytes), (40, 120));
    expect(r.fileId, 'file-1');
    expect(r.localPath, '/out/x.bin');
    expect(r.fraction, closeTo(1 / 3, 1e-9));
  });

  test('failure details are stored and cleared by requeue', () async {
    final t = await repo.create(_up('/a/x.bin'));
    await repo.setProgress(t.id, 50);
    await repo.setState(
      t.id,
      TransferState.failed,
      failureKind: TransferFailureKind.network,
      failureMessage: 'offline',
    );
    final failed = (await repo.get(t.id))!;
    expect(failed.failureKind, TransferFailureKind.network);
    expect(failed.failureMessage, 'offline');

    final again = await repo.requeue(t.id);
    expect(again.state, TransferState.queued);
    expect(again.attempt, 2);
    expect(again.doneBytes, 0);
    expect(again.failureKind, isNull);
    expect(again.failureMessage, '');
  });

  test('requeue is refused while an equal transfer is active', () async {
    final a = await repo.create(_up('/a/x.bin'));
    await repo.setState(a.id, TransferState.failed);
    await repo.create(_up('/a/x.bin'));
    await expectLater(
      repo.requeue(a.id),
      throwsA(isA<DuplicateTransferException>()),
    );
  });

  test('interruptActive and clearFinished', () async {
    final a = await repo.create(_up('/1'));
    final b = await repo.create(_up('/2'));
    final c = await repo.create(_up('/3'));
    await repo.setState(b.id, TransferState.running);
    await repo.setState(c.id, TransferState.succeeded);

    expect(await repo.interruptActive(), 2);
    expect((await repo.get(a.id))!.state, TransferState.interrupted);
    expect((await repo.get(b.id))!.state, TransferState.interrupted);
    expect((await repo.get(c.id))!.state, TransferState.succeeded);

    expect(await repo.clearFinished(), 3);
    expect(await repo.all(), isEmpty);
  });

  test('unknown ids are NotFound', () async {
    await expectLater(
      repo.setState('nope', TransferState.running),
      throwsA(isA<NotFoundException>()),
    );
    expect(await repo.get('nope'), isNull);
  });
}
