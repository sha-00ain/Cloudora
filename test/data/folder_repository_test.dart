import 'package:cloudora/domain/index/index_exceptions.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/index_harness.dart';

void main() {
  late IndexHarness h;
  setUp(() => h = IndexHarness());
  tearDown(() => h.dispose());

  group('create and list', () {
    test('creates root and nested folders, sorted by name', () async {
      final b = await h.folders.create(name: 'b');
      await h.folders.create(name: 'A');
      final inner = await h.folders.create(parentId: b.id, name: 'inner');

      expect((await h.folders.children(null)).map((f) => f.name), ['A', 'b']);
      expect((await h.folders.children(b.id)).single, inner);
      expect(await h.folders.pathOf(inner.id), ['b', 'inner']);
    });

    test('names are trimmed and validated', () async {
      expect((await h.folders.create(name: '  x ')).name, 'x');
      for (final bad in ['', 'a/b', '..']) {
        await expectLater(
          h.folders.create(name: bad),
          throwsA(isA<InvalidNameException>()),
        );
      }
    });

    test('duplicate sibling names conflict, ignoring case', () async {
      await h.folders.create(name: 'Docs');
      await expectLater(
        h.folders.create(name: 'docs'),
        throwsA(isA<NameConflictException>()),
      );
    });

    test('same name under different parents is allowed', () async {
      final a = await h.folders.create(name: 'a');
      await h.folders.create(name: 'x');
      await h.folders.create(parentId: a.id, name: 'x');
    });

    test('unknown parent is NotFound', () async {
      await expectLater(
        h.folders.create(parentId: 'nope', name: 'x'),
        throwsA(isA<NotFoundException>()),
      );
    });

    test('all() lists parents before children', () async {
      final a = await h.folders.create(name: 'a');
      await h.folders.create(parentId: a.id, name: 'a1');
      await h.folders.create(name: 'b');
      expect((await h.folders.all()).map((f) => f.name), ['a', 'a1', 'b']);
    });
  });

  group('rename', () {
    test('renames and keeps the folder in place', () async {
      final a = await h.folders.create(name: 'a');
      final renamed = await h.folders.rename(a.id, 'z');
      expect(renamed.name, 'z');
      expect(renamed.id, a.id);
    });

    test(
      'renaming to a sibling name conflicts; case-only change is fine',
      () async {
        final a = await h.folders.create(name: 'a');
        await h.folders.create(name: 'b');
        await expectLater(
          h.folders.rename(a.id, 'B'),
          throwsA(isA<NameConflictException>()),
        );
        expect((await h.folders.rename(a.id, 'A')).name, 'A');
      },
    );

    test('unknown id is NotFound', () async {
      await expectLater(
        h.folders.rename('nope', 'x'),
        throwsA(isA<NotFoundException>()),
      );
    });
  });

  group('move', () {
    test('moves to another folder and to the root', () async {
      final a = await h.folders.create(name: 'a');
      final b = await h.folders.create(name: 'b');
      final moved = await h.folders.move(b.id, newParentId: a.id);
      expect(moved.parentId, a.id);
      expect(await h.folders.pathOf(b.id), ['a', 'b']);
      final back = await h.folders.move(b.id);
      expect(back.parentId, isNull);
    });

    test('cannot move into itself or a descendant', () async {
      final a = await h.folders.create(name: 'a');
      final b = await h.folders.create(parentId: a.id, name: 'b');
      final c = await h.folders.create(parentId: b.id, name: 'c');
      for (final target in [a.id, b.id, c.id]) {
        await expectLater(
          h.folders.move(a.id, newParentId: target),
          throwsA(isA<InvalidMoveException>()),
          reason: 'into $target',
        );
      }
      expect(await h.folders.pathOf(c.id), ['a', 'b', 'c']);
    });

    test(
      'name clash at the destination is a conflict and changes nothing',
      () async {
        final a = await h.folders.create(name: 'a');
        await h.folders.create(parentId: a.id, name: 'x');
        final x = await h.folders.create(name: 'x');
        await expectLater(
          h.folders.move(x.id, newParentId: a.id),
          throwsA(isA<NameConflictException>()),
        );
        expect((await h.folders.get(x.id))!.parentId, isNull);
      },
    );

    test('unknown destination is NotFound', () async {
      final a = await h.folders.create(name: 'a');
      await expectLater(
        h.folders.move(a.id, newParentId: 'nope'),
        throwsA(isA<NotFoundException>()),
      );
    });
  });

  group('remove', () {
    test('moveContentsUp lifts folders and files to the parent', () async {
      final top = await h.folders.create(name: 'top');
      final mid = await h.folders.create(parentId: top.id, name: 'mid');
      final leaf = await h.folders.create(parentId: mid.id, name: 'leaf');
      final f = await h.addFile('a.txt', folderId: mid.id, message: 1);

      await h.folders.remove(mid.id, mode: FolderRemoval.moveContentsUp);

      expect(await h.folders.get(mid.id), isNull);
      expect((await h.folders.get(leaf.id))!.parentId, top.id);
      expect((await h.files.get(f.id))!.folderId, top.id);
      expect((await h.files.get(f.id))!.isTrashed, isFalse);
    });

    test('moveContentsUp renames on a clash instead of overwriting', () async {
      final top = await h.folders.create(name: 'top');
      final inner = await h.folders.create(parentId: top.id, name: 'inner');
      await h.addFile('a.txt', folderId: top.id, message: 1);
      final moving = await h.addFile('a.txt', folderId: inner.id, message: 2);

      await h.folders.remove(inner.id, mode: FolderRemoval.moveContentsUp);

      final after = await h.files.get(moving.id);
      expect(after!.folderId, top.id);
      expect(after.name, 'a (2).txt');
      expect(await h.files.list(top.id), hasLength(2));
    });

    test(
      'trashContents trashes the whole subtree locally and keeps remote ids',
      () async {
        final top = await h.folders.create(name: 'top');
        final sub = await h.folders.create(parentId: top.id, name: 'sub');
        final f1 = await h.addFile('one.txt', folderId: top.id, message: 11);
        final f2 = await h.addFile('two.txt', folderId: sub.id, message: 22);
        final keep = await h.addFile('keep.txt', message: 33);

        await h.folders.remove(top.id, mode: FolderRemoval.trashContents);

        expect(await h.folders.all(), isEmpty);
        final r1 = (await h.files.get(f1.id))!;
        final r2 = (await h.files.get(f2.id))!;
        expect(r1.isTrashed, isTrue);
        expect(r2.isTrashed, isTrue);
        // The link to the Telegram message is intact: nothing remote was touched
        // and the record can be restored.
        expect(r1.remote, const RemoteKey(IndexHarness.chatId, 11));
        expect(r2.remote, const RemoteKey(IndexHarness.chatId, 22));
        expect((await h.files.get(keep.id))!.isTrashed, isFalse);
        expect(await h.files.list(null, trashed: true), hasLength(2));
      },
    );

    test('removal of an unknown folder is NotFound', () async {
      await expectLater(
        h.folders.remove('nope', mode: FolderRemoval.moveContentsUp),
        throwsA(isA<NotFoundException>()),
      );
    });
  });

  group('ensurePath', () {
    test('creates missing folders once and is idempotent', () async {
      final id = await h.folders.ensurePath(['a', 'b', 'c']);
      final again = await h.folders.ensurePath(['A', 'B', 'C']);
      expect(again, id);
      expect(await h.folders.all(), hasLength(3));
      expect(await h.folders.pathOf(id!), ['a', 'b', 'c']);
    });

    test('empty path is the root', () async {
      expect(await h.folders.ensurePath([]), isNull);
    });

    test('invalid segment creates nothing', () async {
      await expectLater(
        h.folders.ensurePath(['ok', 'bad/seg']),
        throwsA(isA<InvalidNameException>()),
      );
      expect(await h.folders.all(), isEmpty);
    });
  });
}
