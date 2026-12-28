import 'dart:convert';

import 'package:cloudora/domain/index/index_exceptions.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/index/index_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/index_harness.dart';

void main() {
  late IndexHarness h;
  late IndexSnapshotService service;
  setUp(() {
    h = IndexHarness();
    service = IndexSnapshotService(
      folders: h.folders,
      files: h.files,
      clock: () => DateTime.utc(2026, 5, 6),
    );
  });
  tearDown(() => h.dispose());

  Future<void> arrange() async {
    final work = await h.folders.ensurePath(['Work', '2026']);
    await h.folders.ensurePath(['Empty']);
    await h.addFile('plan.pdf', folderId: work, message: 1);
    await h.addFile('loose.txt', message: 2);
    final gone = await h.addFile('old.txt', message: 3);
    await h.files.trash(gone.id);
  }

  test('export lists folders (even empty) and file placements', () async {
    await arrange();
    final s = await service.export();
    expect(s.folders, containsAll(['/Work', '/Work/2026', '/Empty']));
    final byMsg = {for (final f in s.files) f.messageId: f};
    expect(byMsg[1]!.folderPath, '/Work/2026');
    expect(byMsg[2]!.folderPath, '/');
    expect(byMsg[3]!.trashed, isTrue);
  });

  test('contains no secrets-like fields', () async {
    await arrange();
    final text = (await service.export()).encode();
    for (final bad in ['api_hash', 'password', 'session', 'token', 'phone']) {
      expect(text.toLowerCase(), isNot(contains(bad)));
    }
  });

  test('encode/decode round trip', () async {
    await arrange();
    final original = await service.export();
    final decoded = IndexSnapshot.decode(original.encode());
    expect(decoded.encode(), original.encode());
  });

  test(
    'disaster recovery: fresh index + reconcile + import restores layout',
    () async {
      await arrange();
      final text = (await service.export()).encode();

      final fresh = IndexHarness();
      addTearDown(fresh.dispose);
      // Reinstall: Telegram still has the files; they are first indexed flat.
      for (final m in [1, 2, 3]) {
        await fresh.addFile('file$m.bin', message: m);
      }
      final report = await IndexSnapshotService(
        folders: fresh.folders,
        files: fresh.files,
      ).import(IndexSnapshot.decode(text));

      expect(report.filesPlaced, 3);
      expect(report.filesUnmatched, 0);
      final plan = (await fresh.files.byRemote(
        const RemoteKey(IndexHarness.chatId, 1),
      ))!;
      expect(plan.name, 'plan.pdf');
      expect(await fresh.folders.pathOf(plan.folderId!), ['Work', '2026']);
      final old = (await fresh.files.byRemote(
        const RemoteKey(IndexHarness.chatId, 3),
      ))!;
      expect(old.isTrashed, isTrue);
      expect((await fresh.folders.all()).map((f) => f.name), contains('Empty'));
    },
  );

  test(
    'entries without a matching record are reported, not invented',
    () async {
      await arrange();
      final fresh = IndexHarness();
      addTearDown(fresh.dispose);
      final report = await IndexSnapshotService(
        folders: fresh.folders,
        files: fresh.files,
      ).import(await service.export());
      expect(report.filesUnmatched, 3);
      expect(await fresh.files.all(), isEmpty);
    },
  );

  test(
    'import never needs a remote object: a clashing name is renamed',
    () async {
      final d = await h.folders.create(name: 'd');
      await h.addFile('same.txt', folderId: d.id, message: 1);
      final other = await h.addFile('other.txt', message: 2);
      final snapshot = IndexSnapshot(
        createdAt: DateTime.utc(2026),
        folders: const ['/d'],
        files: const [
          SnapshotFile(
            chatId: IndexHarness.chatId,
            messageId: 2,
            folderPath: '/d',
            name: 'same.txt',
            trashed: false,
          ),
        ],
      );
      final report = await service.import(snapshot);
      expect(report.nameConflicts, 1);
      final moved = (await h.files.get(other.id))!;
      expect(moved.folderId, d.id);
      expect(moved.name, 'same (2).txt');
      expect(
        (await h.files.list(d.id)).map((f) => f.name),
        contains('same.txt'),
      );
    },
  );

  test(
    'moving into a folder where the name is taken keeps both files',
    () async {
      final a = await h.addFile('a.txt', message: 1);
      final b = await h.addFile('b.txt', message: 2);
      final d = await h.folders.create(name: 'd');
      final dFile = await h.addFile('b.txt', folderId: d.id, message: 3);
      final snapshot = IndexSnapshot(
        createdAt: DateTime.utc(2026),
        folders: const ['/d'],
        files: const [
          SnapshotFile(
            chatId: IndexHarness.chatId,
            messageId: 1,
            folderPath: '/d',
            name: 'b.txt',
            trashed: false,
          ),
        ],
      );
      await service.import(snapshot);
      final movedA = (await h.files.get(a.id))!;
      expect(movedA.folderId, d.id);
      expect(movedA.name, 'b (2).txt');
      expect((await h.files.get(b.id))!.name, 'b.txt');
      expect((await h.files.get(dFile.id))!.name, 'b.txt');
    },
  );

  SnapshotFile entry(int message, String path, String name) => SnapshotFile(
    chatId: IndexHarness.chatId,
    messageId: message,
    folderPath: path,
    name: name,
    trashed: false,
  );

  IndexSnapshot snapshotOf(List<SnapshotFile> files) => IndexSnapshot(
    createdAt: DateTime.utc(2026),
    folders: const ['/d'],
    files: files,
  );

  test(
    'rename-then-move when the old name is taken at the destination',
    () async {
      final d = await h.folders.create(name: 'd');
      await h.addFile('x.txt', folderId: d.id, message: 2);
      final a = await h.addFile('x.txt', message: 1);
      await service.import(snapshotOf([entry(1, '/d', 'y.txt')]));
      final after = (await h.files.get(a.id))!;
      expect((after.folderId, after.name), (d.id, 'y.txt'));
    },
  );

  test('parks under a temporary name when both folders clash', () async {
    final d = await h.folders.create(name: 'd');
    await h.addFile('x.txt', folderId: d.id, message: 2);
    await h.addFile('y.txt', message: 3);
    final a = await h.addFile('x.txt', message: 1);
    await service.import(snapshotOf([entry(1, '/d', 'y.txt')]));
    final after = (await h.files.get(a.id))!;
    expect((after.folderId, after.name), (d.id, 'y.txt'));
    expect((await h.files.list(null)).map((f) => f.name), ['y.txt']);
    expect((await h.files.list(d.id)).map((f) => f.name), ['x.txt', 'y.txt']);
  });

  group('decode rejects bad input with IndexFormatException', () {
    final good = {
      'format': 'cloudora-index',
      'version': 1,
      'created_at': '2026-01-01T00:00:00Z',
      'folders': <String>[],
      'files': <Object>[],
    };

    test('baseline is valid', () {
      expect(IndexSnapshot.decode(jsonEncode(good)).files, isEmpty);
    });

    for (final entry in <String, Object?>{
      'not json': 'x{',
      'wrong format': {...good, 'format': 'other'},
      'future version': {...good, 'version': 2},
      'no version': {...good}..remove('version'),
      'bad date': {...good, 'created_at': 'nope'},
      'folders not list': {...good, 'folders': 'x'},
      'relative folder': {
        ...good,
        'folders': ['Docs'],
      },
      'file not map': {
        ...good,
        'files': [1],
      },
      'bad file path': {
        ...good,
        'files': [
          {'chat_id': 1, 'message_id': 1, 'folder': 'x', 'name': 'a'},
        ],
      },
      'bad file name': {
        ...good,
        'files': [
          {'chat_id': 1, 'message_id': 1, 'folder': '/', 'name': 'a/b'},
        ],
      },
      'bad ids': {
        ...good,
        'files': [
          {'chat_id': '1', 'message_id': 1, 'folder': '/', 'name': 'a'},
        ],
      },
    }.entries) {
      test(entry.key, () {
        final text = entry.value is String
            ? entry.value! as String
            : jsonEncode(entry.value);
        expect(
          () => IndexSnapshot.decode(text),
          throwsA(isA<IndexFormatException>()),
        );
      });
    }
  });
}
