import 'package:cloudora/data/db/sqlite_tag_repository.dart';
import 'package:cloudora/domain/index/file_categories.dart';
import 'package:cloudora/domain/index/file_query.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/index_harness.dart';

void main() {
  late IndexHarness h;
  late SqliteTagRepository tags;
  setUp(() {
    h = IndexHarness();
    tags = SqliteTagRepository(h.db, ids: h.nextId, clock: h.nextTime);
  });
  tearDown(() => h.dispose());

  Future<List<String>> names(FileQuery q) async => [
    for (final f in await h.files.query(q)) f.name,
  ];

  group('folder and text', () {
    test('lists one folder, excluding trash by default', () async {
      final d = await h.folders.create(name: 'd');
      await h.addFile('root.txt');
      final inD = await h.addFile('in.txt', folderId: d.id);
      final gone = await h.addFile('gone.txt', folderId: d.id);
      await h.files.trash(gone.id);
      expect(await names(const FileQuery()), ['root.txt']);
      expect(await names(FileQuery(folderId: d.id)), ['in.txt']);
      expect(inD.name, 'in.txt');
    });

    test('search spans folders, ignores case, and matches literally', () async {
      final d = await h.folders.create(name: 'd');
      await h.addFile('Report_2026.pdf');
      await h.addFile('notes.txt', folderId: d.id);
      await h.addFile('100%.txt');
      await h.addFile('reportXfinal.txt');
      expect(await names(const FileQuery(anyFolder: true, text: 'REPORT')), [
        'Report_2026.pdf',
        'reportXfinal.txt',
      ]);
      // "_" and "%" are literal, not wildcards.
      expect(await names(const FileQuery(anyFolder: true, text: 'report_')), [
        'Report_2026.pdf',
      ]);
      expect(await names(const FileQuery(anyFolder: true, text: '%')), [
        '100%.txt',
      ]);
    });

    test('search also matches tag names', () async {
      final f = await h.addFile('a.bin');
      await h.addFile('b.bin');
      final t = await tags.ensure('Taxes');
      await tags.assign(f.id, t.id);
      expect(await names(const FileQuery(anyFolder: true, text: 'tax')), [
        'a.bin',
      ]);
    });
  });

  group('categories', () {
    test('by extension and MIME type; "other" is the rest', () async {
      await h.addFile('p.PNG');
      await h.addFile('clip', mime: 'video/mp4');
      await h.addFile('song.mp3');
      await h.addFile('doc.pdf');
      await h.addFile('a.zip');
      await h.addFile('mystery.xyz');
      Future<List<String>> cat(FileCategory c) =>
          names(FileQuery(anyFolder: true, category: c));
      expect(await cat(FileCategory.image), ['p.PNG']);
      expect(await cat(FileCategory.video), ['clip']);
      expect(await cat(FileCategory.audio), ['song.mp3']);
      expect(await cat(FileCategory.document), ['doc.pdf']);
      expect(await cat(FileCategory.archive), ['a.zip']);
      expect(await cat(FileCategory.other), ['mystery.xyz']);
    });

    test('SQL categories agree with categoryOf()', () async {
      final samples = {
        'a.jpg': 'application/octet-stream',
        'b': 'image/webp',
        'c.docx': 'application/octet-stream',
        'd.txt': 'text/plain',
        'e.7z': 'application/octet-stream',
        'f.flac': 'application/octet-stream',
        'g.mkv': 'application/octet-stream',
        'h': 'application/octet-stream',
      };
      for (final e in samples.entries) {
        await h.addFile(e.key, mime: e.value);
      }
      for (final c in FileCategory.values) {
        final sql = await names(FileQuery(anyFolder: true, category: c));
        final dart = [
          for (final e in samples.entries)
            if (categoryOf(e.key, e.value) == c) e.key,
        ];
        expect(sql.toSet(), dart.toSet(), reason: c.name);
      }
    });
  });

  group('stars, tags, state, recent', () {
    test('starred and tag filters', () async {
      final a = await h.addFile('a.bin');
      await h.addFile('b.bin');
      await h.files.setStarred(a.id, true);
      expect(await names(const FileQuery(starredOnly: true, anyFolder: true)), [
        'a.bin',
      ]);
      final t = await tags.ensure('x');
      await tags.assign(a.id, t.id);
      expect(await names(FileQuery(tagId: t.id, anyFolder: true)), ['a.bin']);
      await h.files.setStarred(a.id, false);
      expect((await h.files.get(a.id))!.starred, isFalse);
    });

    test('missing and trash scopes', () async {
      final a = await h.addFile('a.bin');
      final b = await h.addFile('b.bin');
      await h.files.setState(a.id, FileState.missing);
      await h.files.trash(b.id);
      expect(
        await names(const FileQuery(anyFolder: true, state: FileState.missing)),
        ['a.bin'],
      );
      expect(
        await names(const FileQuery(anyFolder: true, trash: TrashScope.only)),
        ['b.bin'],
      );
      expect(
        await names(
          const FileQuery(anyFolder: true, trash: TrashScope.include),
        ),
        ['a.bin', 'b.bin'],
      );
    });

    test('markOpened feeds the Recent collection', () async {
      final a = await h.addFile('a.bin');
      expect((await h.files.get(a.id))!.lastOpenedAt, isNull);
      await h.files.markOpened(a.id);
      expect((await h.files.get(a.id))!.lastOpenedAt, isNotNull);
      final far = DateTime.utc(2100);
      expect(
        await h.files.count(
          SmartCollection.recent.toQuery(far.add(const Duration(days: 60))),
        ),
        0,
      );
      expect(
        await h.files.count(
          SmartCollection.recent.toQuery(DateTime.utc(2026, 1, 15)),
        ),
        1,
      );
    });

    test('large collection uses the 100 MiB threshold', () async {
      await h.addFile('small.bin', size: 10);
      await h.addFile('big.bin', size: SmartCollection.largeBytes);
      expect(await names(SmartCollection.large.toQuery(DateTime.utc(2026))), [
        'big.bin',
      ]);
    });
  });

  group('sorting and counting', () {
    test('name (case-insensitive), size, type, and direction', () async {
      await h.addFile('b.txt', size: 5);
      await h.addFile('A.zip', size: 50);
      await h.addFile('c.apk', size: 1);
      List<String> n(List<FileRecord> l) => [for (final f in l) f.name];
      Future<List<String>> by(FileSort s, {bool desc = false}) async =>
          n(await h.files.query(FileQuery(sort: s, descending: desc)));
      expect(await by(FileSort.name), ['A.zip', 'b.txt', 'c.apk']);
      expect(await by(FileSort.name, desc: true), ['c.apk', 'b.txt', 'A.zip']);
      expect(await by(FileSort.size), ['c.apk', 'b.txt', 'A.zip']);
      expect(await by(FileSort.type), ['c.apk', 'b.txt', 'A.zip']);
      expect(await by(FileSort.added), ['b.txt', 'A.zip', 'c.apk']);
    });

    test('count honours the same filters; limit and offset page', () async {
      for (var i = 0; i < 5; i++) {
        await h.addFile('f$i.txt');
      }
      expect(await h.files.count(const FileQuery()), 5);
      final page = await h.files.query(const FileQuery(limit: 2, offset: 2));
      expect(page.map((f) => f.name), ['f2.txt', 'f3.txt']);
    });
  });
}
