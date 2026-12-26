import 'package:cloudora/domain/index/drive_tools.dart';
import 'package:cloudora/domain/index/file_categories.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:flutter_test/flutter_test.dart';

var _n = 0;

FileRecord _f(
  String name, {
  int size = 10,
  String? folder,
  int day = 1,
  bool trashed = false,
  FileState state = FileState.present,
  String id = '',
}) {
  _n++;
  return FileRecord(
    id: id.isEmpty ? 'f$_n' : id,
    folderId: folder,
    name: name,
    size: size,
    mimeType: '',
    remote: RemoteKey(-1, _n),
    remoteUniqueId: 'u$_n',
    state: state,
    createdAt: DateTime.utc(2026, 1, day),
    updatedAt: DateTime.utc(2026, 1, day),
    trashedAt: trashed ? DateTime.utc(2026, 2) : null,
  );
}

void main() {
  group('findDuplicates', () {
    test('groups by name (any case) and size; oldest is the keeper', () {
      final a = _f('Photo.jpg', size: 100, day: 5, id: 'a');
      final b = _f('photo.JPG', size: 100, day: 2, id: 'b');
      final c = _f('photo.jpg', size: 100, day: 9, folder: 'x', id: 'c');
      final other = _f('photo.jpg', size: 101);
      final g = DriveTools.findDuplicates([a, b, c, other]);
      expect(g, hasLength(1));
      expect(g.single.keeper.id, 'b');
      expect(g.single.extras.map((e) => e.id), ['a', 'c']);
      expect(g.single.wastedBytes, 200);
    });

    test('ignores trashed, missing and empty files', () {
      final g = DriveTools.findDuplicates([
        _f('a.txt', size: 5),
        _f('a.txt', size: 5, trashed: true),
        _f('a.txt', size: 5, state: FileState.missing),
        _f('z', size: 0),
        _f('z', size: 0),
      ]);
      expect(g, isEmpty);
    });

    test('biggest waste first', () {
      final g = DriveTools.findDuplicates([
        _f('small', size: 1),
        _f('small', size: 1),
        _f('big', size: 1000),
        _f('big', size: 1000),
      ]);
      expect(g.map((e) => e.name), ['big', 'small']);
    });
  });

  group('BulkRenamer', () {
    test('replace rule', () {
      final p = BulkRenamer.preview([
        _f('IMG_1.jpg'),
        _f('IMG_2.jpg'),
      ], const ReplaceRule('img_', 'Trip '));
      expect(p.map((e) => e.newName), ['Trip 1.jpg', 'Trip 2.jpg']);
      expect(p.every((e) => e.willRename), isTrue);
    });

    test('empty find leaves names unchanged', () {
      final p = BulkRenamer.preview([_f('a.txt')], const ReplaceRule('', 'x'));
      expect(p.single.status, RenameStatus.unchanged);
    });

    test('affix keeps the extension last', () {
      final p = BulkRenamer.preview([
        _f('a.tar.gz'),
        _f('README'),
      ], const AffixRule(prefix: 'x_', suffix: '_v2'));
      expect(p.map((e) => e.newName), ['x_a.tar_v2.gz', 'x_README_v2']);
    });

    test('sequence numbering with padding and start', () {
      final p = BulkRenamer.preview([
        _f('a.jpg'),
        _f('b.png'),
        _f('c'),
      ], const SequenceRule('Holiday', start: 9, digits: 3));
      expect(p.map((e) => e.newName), [
        'Holiday 009.jpg',
        'Holiday 010.png',
        'Holiday 011',
      ]);
    });

    test('invalid names are flagged', () {
      final p = BulkRenamer.preview([
        _f('a.txt'),
      ], const ReplaceRule('a.txt', 'x/y'));
      expect(p.single.status, RenameStatus.invalid);
    });

    test('conflict with a sibling not in the batch', () {
      final a = _f('a.txt');
      final sibling = _f('B.txt');
      final p = BulkRenamer.preview(
        [a],
        const ReplaceRule('a', 'b'),
        others: [a, sibling],
      );
      expect(p.single.status, RenameStatus.conflict);
    });

    test('same name in a different folder is fine', () {
      final a = _f('a.txt');
      final elsewhere = _f('b.txt', folder: 'other');
      final p = BulkRenamer.preview(
        [a],
        const ReplaceRule('a', 'b'),
        others: [elsewhere],
      );
      expect(p.single.status, RenameStatus.ok);
    });

    test('renaming onto a name another batch file keeps is a conflict', () {
      final p = BulkRenamer.preview([
        _f('x1.doc'),
        _f('y1.doc'),
      ], const ReplaceRule('x', 'y'));
      expect(p.first.status, RenameStatus.conflict);
      expect(p.last.status, RenameStatus.unchanged);
    });

    test('numbering gives every file its own name', () {
      final p = BulkRenamer.preview([
        _f('x.txt'),
        _f('y.txt'),
      ], const SequenceRule('n'));
      expect(p.map((e) => e.status), [RenameStatus.ok, RenameStatus.ok]);
    });
  });

  group('DriveAnalytics', () {
    test('totals, categories, folders, largest, trash', () {
      final folders = [
        Folder(
          id: 'p',
          parentId: null,
          name: 'Pics',
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      ];
      final d = DriveAnalytics.compute(
        [
          _f('a.jpg', size: 300, folder: 'p'),
          _f('b.mp4', size: 700),
          _f('c.txt', size: 50),
          _f('gone.zip', size: 999, trashed: true),
          _f('lost.bin', size: 5, state: FileState.missing),
        ],
        folders,
        rootName: 'root',
        largestCount: 2,
      );
      expect(d.totalFiles, 3);
      expect(d.totalBytes, 1050);
      expect(d.trashedFiles, 1);
      expect(d.trashedBytes, 999);
      expect(d.byCategory.first.category, FileCategory.video);
      expect(d.byCategory.map((c) => c.count).reduce((a, b) => a + b), 3);
      expect(d.largest.map((f) => f.name), ['b.mp4', 'a.jpg']);
      expect(d.byFolder.first.name, 'root');
      expect(d.byFolder.map((f) => f.name), contains('Pics'));
    });

    test('empty drive', () {
      final d = DriveAnalytics.compute(const [], const []);
      expect(d.totalFiles, 0);
      expect(d.byCategory, isEmpty);
    });
  });
}
