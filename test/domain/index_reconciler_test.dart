import 'package:cloudora/domain/index/caption_codec.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/index/index_reconciler.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/index_harness.dart';

RemoteListing listing(List<RemoteFile> files, {bool complete = true}) =>
    RemoteListing(
      chatId: IndexHarness.chatId,
      files: files,
      complete: complete,
    );

void main() {
  late IndexHarness h;
  late IndexReconciler reconciler;
  setUp(() {
    h = IndexHarness();
    reconciler = IndexReconciler(folders: h.folders, files: h.files);
  });
  tearDown(() => h.dispose());

  test('new remote files become records at the root', () async {
    final report = await reconciler.reconcile(
      listing([remoteFile(1, name: 'a.txt'), remoteFile(2, name: 'b.txt')]),
    );
    expect(report.added, 2);
    expect(report.markedMissing, 0);
    expect((await h.files.list(null)).map((f) => f.name), ['a.txt', 'b.txt']);
  });

  test('a Cloudora caption places the file and creates its folders', () async {
    await reconciler.reconcile(
      listing([
        remoteFile(
          1,
          name: 'plan.pdf',
          caption: encodeCaption(['Work', '2026']),
        ),
      ]),
    );
    final folder = await h.folders.ensurePath(['Work', '2026']);
    expect((await h.files.list(folder)).single.name, 'plan.pdf');
    expect(await h.folders.all(), hasLength(2)); // ensurePath reused them
  });

  test('foreign or broken captions leave the file unfiled', () async {
    await reconciler.reconcile(
      listing([
        remoteFile(1, name: 'a.txt', caption: 'holiday'),
        remoteFile(2, name: 'b.txt', caption: 'cloudora:v1 {oops'),
      ]),
    );
    expect(await h.files.list(null), hasLength(2));
    expect(await h.folders.all(), isEmpty);
  });

  test(
    'name clashes get a numeric suffix; empty names get a fallback',
    () async {
      await reconciler.reconcile(
        listing([
          remoteFile(1, name: 'a.txt'),
          remoteFile(2, name: 'A.TXT'),
          remoteFile(3, name: ''),
          remoteFile(4, name: 'bad/name'),
        ]),
      );
      final names = (await h.files.list(null)).map((f) => f.name).toList();
      expect(names, containsAll(['a.txt', 'A (2).TXT', 'file-3', 'file-4']));
      expect(names, hasLength(4));
    },
  );

  test('re-running with the same listing changes nothing', () async {
    final l = listing([remoteFile(1), remoteFile(2, name: 'b.txt')]);
    await reconciler.reconcile(l);
    final before = await h.files.all();
    final report = await reconciler.reconcile(l);
    expect(
      report.added + report.updated + report.restored + report.markedMissing,
      0,
    );
    expect(await h.files.all(), before);
  });

  test("the user's placement and name win over Telegram's", () async {
    await reconciler.reconcile(
      listing([
        remoteFile(1, name: 'a.txt', caption: encodeCaption(['X'])),
      ]),
    );
    final record = (await h.files.byRemote(
      const RemoteKey(IndexHarness.chatId, 1),
    ))!;
    final mine = await h.folders.create(name: 'Mine');
    await h.files.move(record.id, folderId: mine.id);
    await h.files.rename(record.id, 'renamed.txt');

    await reconciler.reconcile(
      listing([
        remoteFile(1, name: 'a.txt', caption: encodeCaption(['X'])),
      ]),
    );
    final after = (await h.files.get(record.id))!;
    expect(after.folderId, mine.id);
    expect(after.name, 'renamed.txt');
  });

  test(
    'changed remote metadata is refreshed without touching placement',
    () async {
      await reconciler.reconcile(listing([remoteFile(1, size: 10)]));
      final report = await reconciler.reconcile(
        listing([remoteFile(1, size: 99, uniqueId: 'changed')]),
      );
      expect(report.updated, 1);
      final r = (await h.files.byRemote(
        const RemoteKey(IndexHarness.chatId, 1),
      ))!;
      expect(r.size, 99);
      expect(r.remoteUniqueId, 'changed');
    },
  );

  group('deleted or missing remote files', () {
    test('absent from a complete listing -> missing, record kept', () async {
      await reconciler.reconcile(
        listing([remoteFile(1), remoteFile(2, name: 'b')]),
      );
      final report = await reconciler.reconcile(
        listing([remoteFile(2, name: 'b')]),
      );
      expect(report.markedMissing, 1);
      final gone = (await h.files.byRemote(
        const RemoteKey(IndexHarness.chatId, 1),
      ))!;
      expect(gone.state, FileState.missing);
      expect(await h.files.all(), hasLength(2)); // nothing deleted locally
    });

    test('an INCOMPLETE listing never marks anything missing', () async {
      await reconciler.reconcile(
        listing([remoteFile(1), remoteFile(2, name: 'b')]),
      );
      final report = await reconciler.reconcile(
        listing([remoteFile(2, name: 'b')], complete: false),
      );
      expect(report.markedMissing, 0);
      expect(report.skippedMissingCheck, isTrue);
      for (final f in await h.files.all()) {
        expect(f.state, FileState.present);
      }
    });

    test('an empty complete listing marks all of that chat missing', () async {
      await reconciler.reconcile(
        listing([remoteFile(1), remoteFile(2, name: 'b')]),
      );
      final report = await reconciler.reconcile(listing([]));
      expect(report.markedMissing, 2);
    });

    test(
      'a file that comes back is restored with its placement intact',
      () async {
        await reconciler.reconcile(listing([remoteFile(1)]));
        final r = (await h.files.byRemote(
          const RemoteKey(IndexHarness.chatId, 1),
        ))!;
        final d = await h.folders.create(name: 'd');
        await h.files.move(r.id, folderId: d.id);

        await reconciler.reconcile(listing([]));
        final report = await reconciler.reconcile(listing([remoteFile(1)]));
        expect(report.restored, 1);
        final back = (await h.files.get(r.id))!;
        expect(back.state, FileState.present);
        expect(back.folderId, d.id);
      },
    );

    test(
      'trashed records are still tracked and stay trashed on return',
      () async {
        await reconciler.reconcile(listing([remoteFile(1)]));
        final r = (await h.files.byRemote(
          const RemoteKey(IndexHarness.chatId, 1),
        ))!;
        await h.files.trash(r.id);
        await reconciler.reconcile(listing([]));
        expect((await h.files.get(r.id))!.state, FileState.missing);
        await reconciler.reconcile(listing([remoteFile(1)]));
        final back = (await h.files.get(r.id))!;
        expect(back.state, FileState.present);
        expect(back.isTrashed, isTrue);
      },
    );
  });

  test(
    'records of another chat are never touched; foreign items are ignored',
    () async {
      await h.addFile('other.txt', message: 77); // chat -1001
      final other = await h.files.insert(
        const NewFile(
          folderId: null,
          name: 'elsewhere.txt',
          size: 1,
          mimeType: '',
          remote: RemoteKey(-2002, 5),
          remoteUniqueId: 'x',
        ),
      );
      final report = await reconciler.reconcile(
        RemoteListing(
          chatId: -2002,
          files: [remoteFile(9, chatId: -1001)],
          complete: true,
        ),
      );
      expect(report.ignoredOtherChat, 1);
      expect(report.added, 0);
      // Listing for chat -2002 is complete and empty -> only chat -2002 records
      // are marked missing; the -1001 record stays present.
      expect((await h.files.get(other.id))!.state, FileState.missing);
      expect(
        (await h.files.byRemote(const RemoteKey(-1001, 77)))!.state,
        FileState.present,
      );
    },
  );

  test('duplicate entries in one listing are indexed once', () async {
    final report = await reconciler.reconcile(
      listing([remoteFile(1), remoteFile(1)]),
    );
    expect(report.added, 1);
  });
}
