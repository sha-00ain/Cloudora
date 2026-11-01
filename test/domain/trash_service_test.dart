import 'package:cloudora/domain/index/index_exceptions.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/index/trash_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/files_fixture.dart';
import '../support/index_harness.dart';

void main() {
  late IndexHarness h;
  late FakeRemoteDeleter remote;
  late TrashService svc;
  setUp(() {
    h = IndexHarness();
    remote = FakeRemoteDeleter();
    svc = TrashService(files: h.files, remote: remote, chunkSize: 2);
  });
  tearDown(() => h.dispose());

  test('trash and restore never touch Telegram', () async {
    final a = await h.addFile('a');
    final r = await svc.trash([a.id]);
    expect(r.done, [a.id]);
    expect((await h.files.get(a.id))!.isTrashed, isTrue);
    await svc.restore([a.id]);
    expect((await h.files.get(a.id))!.isTrashed, isFalse);
    expect(remote.calls, isEmpty);
  });

  test('purge refuses files that are not in the trash', () async {
    final a = await h.addFile('a', message: 7);
    final r = await svc.purgeFromTelegram([a.id]);
    expect(r.done, isEmpty);
    expect(r.failed[a.id], isA<InvalidMoveException>());
    expect(remote.calls, isEmpty);
    expect(await h.files.get(a.id), isNotNull);
  });

  test('purge deletes in chunks, then forgets the local rows', () async {
    final ids = <String>[];
    for (var i = 1; i <= 5; i++) {
      final f = await h.addFile('f$i', message: i);
      await h.files.trash(f.id);
      ids.add(f.id);
    }
    final r = await svc.purgeFromTelegram(ids);
    expect(r.done, hasLength(5));
    expect(remote.calls.map((c) => c.$2.length), [2, 2, 1]);
    expect(remote.calls.every((c) => c.$1 == IndexHarness.chatId), isTrue);
    expect(await h.files.all(), isEmpty);
  });

  test('a failed Telegram delete keeps the local rows', () async {
    final f = await h.addFile('a', message: 1);
    await h.files.trash(f.id);
    remote.error = StateError('offline');
    final r = await svc.purgeFromTelegram([f.id]);
    expect(r.done, isEmpty);
    expect(r.hasFailures, isTrue);
    expect((await h.files.get(f.id))!.isTrashed, isTrue);
  });

  test('a failing chunk does not block later chunks being reported', () async {
    final ids = <String>[];
    for (var i = 1; i <= 3; i++) {
      final f = await h.addFile('f$i', message: i);
      await h.files.trash(f.id);
      ids.add(f.id);
    }
    remote.error = StateError('x');
    final r = await svc.purgeFromTelegram(ids);
    expect(r.failed.keys.toSet(), ids.toSet());
  });

  test('emptyTrash purges every trashed file and nothing else', () async {
    final live = await h.addFile('live', message: 1);
    final dead = await h.addFile('dead', message: 2);
    await h.files.trash(dead.id);
    final r = await svc.emptyTrash();
    expect(r.done, [dead.id]);
    expect(remote.calls.single.$2, [2]);
    expect(await h.files.get(live.id), isNotNull);
  });

  test('forgetMissing only drops files that are missing, locally', () async {
    final a = await h.addFile('a');
    final b = await h.addFile('b');
    await h.files.setState(a.id, FileState.missing);
    final r = await svc.forgetMissing([a.id, b.id]);
    expect(r.done, [a.id]);
    expect(r.failed.keys, [b.id]);
    expect(remote.calls, isEmpty);
    expect(await h.files.get(b.id), isNotNull);
  });
}
