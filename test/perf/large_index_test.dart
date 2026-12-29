import 'package:cloudora/data/db/sqlite_tag_repository.dart';
import 'package:cloudora/domain/index/file_query.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/index_harness.dart';

/// Large-list behaviour on an in-memory database.
///
/// The timings are printed as measured on whatever machine runs the test (CI
/// runner or laptop); they are NOT benchmark claims. The assertions use very
/// generous ceilings so only a pathological regression (for example a lost
/// index turning a query quadratic) fails the build. Correctness at this size
/// is the main point.
const _files = 20000;
const _folders = 40;

void main() {
  late IndexHarness h;
  final folderIds = <String>[];

  setUpAll(() async {
    h = IndexHarness();
    for (var i = 0; i < _folders; i++) {
      folderIds.add((await h.folders.create(name: 'folder $i')).id);
    }
    final sw = Stopwatch()..start();
    h.db.transaction(() {
      for (var i = 0; i < _files; i++) {
        h.db.raw.execute(
          'INSERT INTO files (id, folder_id, name, size, mime_type, '
          'remote_chat_id, remote_message_id, remote_unique_id, state, '
          'created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            'f$i',
            folderIds[i % _folders],
            'file-$i.${i % 3 == 0
                ? 'jpg'
                : i % 3 == 1
                ? 'pdf'
                : 'zip'}',
            i * 1000,
            'application/octet-stream',
            IndexHarness.chatId,
            1000 + i,
            'u$i',
            'present',
            1700000000000 + i,
            1700000000000 + i,
          ],
        );
      }
    });
    // ignore: avoid_print
    print('perf: inserted $_files rows in ${sw.elapsedMilliseconds} ms');
  });
  tearDownAll(() => h.dispose());

  Future<T> timed<T>(
    String label,
    Future<T> Function() body,
    int ceilingMs,
  ) async {
    final sw = Stopwatch()..start();
    final r = await body();
    // ignore: avoid_print
    print('perf: $label took ${sw.elapsedMilliseconds} ms');
    expect(sw.elapsedMilliseconds, lessThan(ceilingMs), reason: label);
    return r;
  }

  test('listing one folder returns exactly its files', () async {
    final list = await timed(
      'list folder',
      () => h.files.query(FileQuery(folderId: folderIds[3])),
      5000,
    );
    expect(list, hasLength(_files ~/ _folders));
    expect(list.every((f) => f.folderId == folderIds[3]), isTrue);
  });

  test('search across the whole index', () async {
    final hits = await timed(
      'search "file-1999"',
      () => h.files.query(const FileQuery(anyFolder: true, text: 'file-1999')),
      5000,
    );
    // file-1999 and file-1999x (10 numbers) -> 1 + 10 = 11 names start with it.
    expect(hits, hasLength(11));
  });

  test('category filter and count agree', () async {
    final images = await timed(
      'count images',
      () => h.files.count(SmartCollection.images.toQuery(DateTime.utc(2026))),
      5000,
    );
    expect(images, (_files + 2) ~/ 3);
  });

  test('sorted, paged listing is stable and complete', () async {
    final seen = <String>{};
    for (var offset = 0; offset < _files; offset += 5000) {
      final page = await h.files.query(
        FileQuery(
          anyFolder: true,
          sort: FileSort.size,
          descending: true,
          limit: 5000,
          offset: offset,
        ),
      );
      expect(page, hasLength(5000));
      seen.addAll(page.map((f) => f.id));
    }
    expect(seen, hasLength(_files));
  });

  test('tags for a screenful of files come from one query', () async {
    final tags = SqliteTagRepository(h.db, ids: h.nextId, clock: h.nextTime);
    final tag = await tags.ensure('bulk');
    for (var i = 0; i < 500; i++) {
      await tags.assign('f$i', tag.id);
    }
    final ids = [for (var i = 0; i < 1000; i++) 'f$i'];
    final map = await timed(
      'tagsOfFiles x1000',
      () => tags.tagsOfFiles(ids),
      5000,
    );
    expect(map, hasLength(500));
    expect((await tags.all()).single.fileCount, 500);
  });

  test('the whole index can be counted', () async {
    expect(await h.files.count(const FileQuery(anyFolder: true)), _files);
  });
}
