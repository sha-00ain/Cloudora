import 'package:cloudora/domain/index/index_exceptions.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/index_harness.dart';

void main() {
  late IndexHarness h;
  setUp(() => h = IndexHarness());
  tearDown(() => h.dispose());

  test(
    'insert stores the record as present and findable by remote key',
    () async {
      final f = await h.addFile('a.txt', message: 5, size: 123);
      expect(f.state, FileState.present);
      expect(f.size, 123);
      expect(f.isTrashed, isFalse);
      expect(
        await h.files.byRemote(const RemoteKey(IndexHarness.chatId, 5)),
        f,
      );
      expect(
        await h.files.byRemote(const RemoteKey(IndexHarness.chatId, 6)),
        isNull,
      );
    },
  );

  test('the same Telegram message cannot be indexed twice', () async {
    await h.addFile('a.txt', message: 5);
    await expectLater(h.addFile('b.txt', message: 5), throwsA(anything));
    expect(await h.files.all(), hasLength(1));
  });

  test('name rules apply per folder, ignoring case', () async {
    final d = await h.folders.create(name: 'd');
    await h.addFile('a.txt', message: 1);
    await expectLater(
      h.addFile('A.TXT', message: 2),
      throwsA(isA<NameConflictException>()),
    );
    await h.addFile('a.txt', folderId: d.id, message: 3);
    await expectLater(
      h.addFile('', message: 4),
      throwsA(isA<InvalidNameException>()),
    );
  });

  test('unknown folder is NotFound', () async {
    await expectLater(
      h.addFile('a.txt', folderId: 'nope', message: 1),
      throwsA(isA<NotFoundException>()),
    );
  });

  test('rename and move respect conflicts', () async {
    final d = await h.folders.create(name: 'd');
    final a = await h.addFile('a.txt', message: 1);
    await h.addFile('b.txt', message: 2);
    await h.addFile('a.txt', folderId: d.id, message: 3);

    await expectLater(
      h.files.rename(a.id, 'B.txt'),
      throwsA(isA<NameConflictException>()),
    );
    await expectLater(
      h.files.move(a.id, folderId: d.id),
      throwsA(isA<NameConflictException>()),
    );
    expect((await h.files.rename(a.id, 'c.txt')).name, 'c.txt');
    expect((await h.files.move(a.id, folderId: d.id)).folderId, d.id);
  });

  test('list is scoped to a folder and sorted', () async {
    final d = await h.folders.create(name: 'd');
    await h.addFile('b.txt', message: 1);
    await h.addFile('A.txt', message: 2);
    await h.addFile('z.txt', folderId: d.id, message: 3);
    expect((await h.files.list(null)).map((f) => f.name), ['A.txt', 'b.txt']);
    expect((await h.files.list(d.id)).map((f) => f.name), ['z.txt']);
  });

  group('trash', () {
    test(
      'trash hides from lists and frees the name; restore returns it',
      () async {
        final d = await h.folders.create(name: 'd');
        final a = await h.addFile('a.txt', folderId: d.id, message: 1);

        final trashed = await h.files.trash(a.id);
        expect(trashed.isTrashed, isTrue);
        expect(await h.files.list(d.id), isEmpty);
        expect(await h.files.list(null, trashed: true), hasLength(1));

        // The name is free again while the original is in the trash.
        final replacement = await h.addFile(
          'a.txt',
          folderId: d.id,
          message: 2,
        );

        final restored = await h.files.restore(a.id);
        expect(restored.isTrashed, isFalse);
        expect(restored.folderId, d.id);
        expect(
          restored.name,
          'a (2).txt',
        ); // clash resolved, nothing overwritten
        expect((await h.files.get(replacement.id))!.name, 'a.txt');
      },
    );

    test('restore falls back to the root when the folder is gone', () async {
      final d = await h.folders.create(name: 'd');
      final a = await h.addFile('a.txt', folderId: d.id, message: 1);
      await h.folders.remove(d.id, mode: FolderRemoval.trashContents);
      final restored = await h.files.restore(a.id);
      expect(restored.folderId, isNull);
      expect(restored.isTrashed, isFalse);
    });

    test('trashing twice and restoring a live file are no-ops', () async {
      final a = await h.addFile('a.txt', message: 1);
      expect((await h.files.restore(a.id)).isTrashed, isFalse);
      final once = await h.files.trash(a.id);
      final twice = await h.files.trash(a.id);
      expect(twice.trashedAt, once.trashedAt);
    });
  });

  test('setState and updateRemoteMetadata change only what they say', () async {
    final d = await h.folders.create(name: 'd');
    final a = await h.addFile('a.txt', folderId: d.id, message: 1);
    final missing = await h.files.setState(a.id, FileState.missing);
    expect(missing.state, FileState.missing);
    final updated = await h.files.updateRemoteMetadata(
      a.id,
      size: 999,
      mimeType: 'text/plain',
      remoteUniqueId: 'new',
    );
    expect(updated.size, 999);
    expect(updated.mimeType, 'text/plain');
    expect(updated.remoteUniqueId, 'new');
    expect(updated.name, 'a.txt');
    expect(updated.folderId, d.id);
    expect(updated.state, FileState.missing);
  });

  test('forget removes only the local row', () async {
    final a = await h.addFile('a.txt', message: 1);
    await h.files.forget(a.id);
    expect(await h.files.get(a.id), isNull);
    await expectLater(h.files.forget(a.id), throwsA(isA<NotFoundException>()));
  });
}
