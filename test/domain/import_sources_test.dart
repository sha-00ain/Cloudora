import 'package:cloudora/domain/index/caption_codec.dart';
import 'package:cloudora/domain/index/import_sources.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/index/index_reconciler.dart';
import 'package:cloudora/domain/index/trash_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/files_fixture.dart';
import '../support/import_fakes.dart';
import '../support/index_harness.dart';

void main() {
  const news = ImportSource(
    chatId: -500,
    title: 'News',
    kind: ImportKind.channel,
  );
  late IndexHarness h;
  late FakeChatFiles chats;
  late ImportService svc;

  RemoteListing listing(int chat, List<int> messages, {bool complete = true}) =>
      RemoteListing(
        chatId: chat,
        files: [
          for (final m in messages)
            remoteFile(m, name: 'f$m.pdf', chatId: chat),
        ],
        complete: complete,
      );

  setUp(() {
    h = IndexHarness();
    chats = FakeChatFiles();
    svc = ImportService(
      meta: h.db,
      chats: chats,
      reconciler: IndexReconciler(folders: h.folders, files: h.files),
      files: h.files,
      storageChatId: () async => IndexHarness.chatId,
    );
  });
  tearDown(() => h.dispose());

  test('adding a source reads its files into Imported/<title>', () async {
    chats.listings[-500] = listing(-500, [1, 2]);
    final r = await svc.add(news);
    expect(r.added, 2);
    expect(r.failed, isFalse);
    final folder = await h.folders.ensurePath(['Imported', 'News']);
    expect((await h.files.list(folder)).map((f) => f.name), [
      'f1.pdf',
      'f2.pdf',
    ]);
    expect((await svc.sources()).single.chatId, -500);
  });

  test('a caption path in a foreign chat is ignored', () async {
    chats.listings[-500] = RemoteListing(
      chatId: -500,
      files: [
        remoteFile(
          1,
          name: 'x.pdf',
          chatId: -500,
          caption: encodeCaption(['Mine']),
        ),
      ],
      complete: true,
    );
    await svc.add(news);
    final folder = await h.folders.ensurePath(['Imported', 'News']);
    expect((await h.files.list(folder)).single.name, 'x.pdf');
    expect(await h.files.list(await h.folders.ensurePath(['Mine'])), isEmpty);
  });

  test('the storage chat cannot be imported', () async {
    await expectLater(
      svc.add(
        const ImportSource(chatId: IndexHarness.chatId, title: 'Cloudora'),
      ),
      throwsArgumentError,
    );
    expect(await svc.sources(), isEmpty);
  });

  test('a rescan adds new files and marks vanished ones missing', () async {
    chats.listings[-500] = listing(-500, [1, 2]);
    await svc.add(news);
    chats.listings[-500] = listing(-500, [2, 3]);
    final r = (await svc.scanAll()).single;
    expect(r.added, 1);
    expect(r.markedMissing, 1);
    final gone = await h.files.byRemote(const RemoteKey(-500, 1));
    expect(gone!.state, FileState.missing);
  });

  test('an incomplete listing marks nothing missing', () async {
    chats.listings[-500] = listing(-500, [1, 2]);
    await svc.add(news);
    chats.listings[-500] = listing(-500, [2], complete: false);
    final r = (await svc.scanAll()).single;
    expect(r.markedMissing, 0);
    expect(r.incomplete, isTrue);
  });

  test('an unreadable chat is reported and changes nothing', () async {
    chats.listings[-500] = listing(-500, [1]);
    await svc.add(news);
    chats.errors[-500] = StateError('left the channel');
    final r = (await svc.scanAll()).single;
    expect(r.failed, isTrue);
    expect(
      (await h.files.byRemote(const RemoteKey(-500, 1)))!.state,
      FileState.present,
    );
  });

  test('removing a source forgets only its own rows', () async {
    final mine = await h.addFile('mine.txt', message: 9);
    chats.listings[-500] = listing(-500, [1, 2]);
    await svc.add(news);
    expect(await svc.remove(-500), 2);
    expect(await svc.sources(), isEmpty);
    expect(await h.files.byRemote(const RemoteKey(-500, 1)), isNull);
    expect(await h.files.get(mine.id), isNotNull);
  });

  test('candidates leave out chats already added', () async {
    chats.found = [news, const ImportSource(chatId: -600, title: 'Dev')];
    await svc.add(news);
    expect((await svc.candidates()).map((c) => c.chatId), [-600]);
  });

  test('odd chat titles become safe folder names', () async {
    chats.listings[-7] = listing(-7, [1]);
    await svc.add(const ImportSource(chatId: -7, title: ' News/Tech. '));
    final folder = await h.folders.ensurePath(['Imported', 'News Tech']);
    expect((await h.files.list(folder)).single.name, 'f1.pdf');
    chats.listings[-8] = listing(-8, [1]);
    final r = await svc.add(const ImportSource(chatId: -8, title: '///'));
    expect(r.failed, isFalse);
  });

  group('trash guard', () {
    late FakeRemoteDeleter deleter;
    TrashService make(Future<int?> Function()? storage) =>
        TrashService(files: h.files, remote: deleter, storageChatId: storage);

    setUp(() => deleter = FakeRemoteDeleter());

    test(
      'imported files are forgotten locally, never deleted on Telegram',
      () async {
        chats.listings[-500] = listing(-500, [1]);
        await svc.add(news);
        final imported = (await h.files.byRemote(const RemoteKey(-500, 1)))!;
        final own = await h.addFile('own.txt', message: 5);
        final trash = make(() async => IndexHarness.chatId);
        await trash.trash([imported.id, own.id]);

        final r = await trash.purgeFromTelegram([imported.id, own.id]);
        expect(r.done, containsAll([imported.id, own.id]));
        expect(deleter.calls, hasLength(1));
        expect(deleter.calls.single.$1, IndexHarness.chatId);
        expect(deleter.calls.single.$2, [5]);
        expect(await h.files.get(imported.id), isNull);
      },
    );

    test(
      'with an unknown storage chat nothing is deleted on Telegram',
      () async {
        final f = await h.addFile('own.txt', message: 5);
        final trash = make(() async => null);
        await trash.trash([f.id]);
        await trash.purgeFromTelegram([f.id]);
        expect(deleter.calls, isEmpty);
        expect(await h.files.get(f.id), isNull);
      },
    );

    test('without a guard the old behaviour is unchanged', () async {
      final f = await h.addFile('own.txt', message: 5);
      final trash = make(null);
      await trash.trash([f.id]);
      await trash.purgeFromTelegram([f.id]);
      expect(deleter.calls, hasLength(1));
    });
  });
}
