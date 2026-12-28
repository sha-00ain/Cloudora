import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/sharing/share_models.dart';
import 'package:cloudora/domain/sharing/share_ports.dart';
import 'package:cloudora/domain/sharing/share_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/index_harness.dart';

class FakeGateway implements ShareGateway {
  final calls = <(int from, List<int> ids, int to)>[];
  final failFor = <int>{};

  @override
  Future<List<ShareTarget>> targets() async => const [];

  @override
  Future<void> forward({
    required int fromChatId,
    required List<int> messageIds,
    required int toChatId,
  }) async {
    if (failFor.contains(toChatId)) throw StateError('refused');
    calls.add((fromChatId, messageIds, toChatId));
  }
}

const _alice = ShareTarget(chatId: 1, title: 'Alice', kind: ShareKind.person);
const _team = ShareTarget(chatId: 2, title: 'Team', kind: ShareKind.group);

void main() {
  late IndexHarness h;
  late FakeGateway gw;
  late ShareService svc;
  setUp(() {
    h = IndexHarness();
    gw = FakeGateway();
    svc = ShareService(
      files: h.files,
      folders: h.folders,
      gateway: gw,
      batchSize: 2,
    );
  });
  tearDown(() => h.dispose());

  test('sends the chosen files to each chat, in message order', () async {
    final a = await h.addFile('a.txt', message: 30);
    final b = await h.addFile('b.txt', message: 10);
    final out = await svc.share(
      fileIds: [a.id, b.id],
      targets: [_alice, _team],
    );
    expect(out.files, 2);
    expect(out.deliveredTo, [_alice, _team]);
    expect(gw.calls.map((c) => '${c.$2}->${c.$3}'), [
      '[10, 30]->1',
      '[10, 30]->2',
    ]);
  });

  test(
    'a folder includes every level; trashed and missing files are skipped',
    () async {
      final top = await h.folders.create(name: 'top');
      final sub = await h.folders.create(parentId: top.id, name: 'sub');
      await h.addFile('x.txt', folderId: top.id, message: 1);
      await h.addFile('y.txt', folderId: sub.id, message: 2);
      final gone = await h.addFile('gone.txt', folderId: sub.id, message: 3);
      await h.files.setState(gone.id, FileState.missing);
      final bin = await h.addFile('bin.txt', folderId: top.id, message: 4);
      await h.files.trash(bin.id);
      await h.addFile('other.txt', message: 5); // outside the folder

      final files = await svc.collect(folderIds: [top.id]);
      expect(files.map((f) => f.name), ['x.txt', 'y.txt']);
    },
  );

  test('a file in a chosen folder and chosen directly is sent once', () async {
    final d = await h.folders.create(name: 'd');
    final f = await h.addFile('f.txt', folderId: d.id, message: 7);
    final out = await svc.share(
      fileIds: [f.id],
      folderIds: [d.id],
      targets: [_alice],
    );
    expect(out.files, 1);
    expect(gw.calls.single.$2, [7]);
  });

  test('large selections are sent in batches', () async {
    final ids = <String>[];
    for (var i = 1; i <= 5; i++) {
      ids.add((await h.addFile('f$i', message: i)).id);
    }
    await svc.share(fileIds: ids, targets: [_alice]);
    expect(gw.calls.map((c) => c.$2), [
      [1, 2],
      [3, 4],
      [5],
    ]);
  });

  test('a refusing chat is reported; the others still get the files', () async {
    final f = await h.addFile('f.txt', message: 9);
    gw.failFor.add(1);
    final out = await svc.share(fileIds: [f.id], targets: [_alice, _team]);
    expect(out.failedTo, [_alice]);
    expect(out.deliveredTo, [_team]);
    expect(out.allDelivered, isFalse);
  });

  test('nothing to share sends nothing', () async {
    final out = await svc.share(targets: [_alice]);
    expect(out.nothingToShare, isTrue);
    expect(gw.calls, isEmpty);
  });
}
