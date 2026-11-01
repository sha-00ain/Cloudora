import 'package:cloudora/data/db/sqlite_tag_repository.dart';
import 'package:cloudora/domain/index/index_exceptions.dart';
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

  test('ensure trims, reuses a tag ignoring case, and validates', () async {
    final a = await tags.ensure('  Work ');
    expect(a.name, 'Work');
    expect((await tags.ensure('WORK')).id, a.id);
    await expectLater(tags.ensure('  '), throwsA(isA<InvalidNameException>()));
    await expectLater(
      tags.ensure('x' * 41),
      throwsA(isA<InvalidNameException>()),
    );
    await expectLater(
      tags.ensure('bad\nname'),
      throwsA(isA<InvalidNameException>()),
    );
    expect(await tags.all(), hasLength(1));
  });

  test('assign is idempotent; counts ignore trashed files', () async {
    final f1 = await h.addFile('a');
    final f2 = await h.addFile('b');
    final t = await tags.ensure('t');
    await tags.assign(f1.id, t.id);
    await tags.assign(f1.id, t.id);
    await tags.assign(f2.id, t.id);
    expect((await tags.all()).single.fileCount, 2);
    await h.files.trash(f2.id);
    expect((await tags.all()).single.fileCount, 1);
    await tags.unassign(f1.id, t.id);
    expect((await tags.all()).single.fileCount, 0);
  });

  test('tagsOfFiles returns tags per file in name order', () async {
    final f = await h.addFile('a');
    final z = await tags.ensure('z');
    final b = await tags.ensure('B');
    await tags.assign(f.id, z.id);
    await tags.assign(f.id, b.id);
    final map = await tags.tagsOfFiles([f.id, 'nope']);
    expect(map[f.id]!.map((t) => t.name), ['B', 'z']);
    expect(map.containsKey('nope'), isFalse);
    expect((await tags.tagsOf(f.id)), hasLength(2));
  });

  test('rename conflicts are rejected; delete removes links only', () async {
    final f = await h.addFile('a');
    final a = await tags.ensure('a');
    await tags.ensure('b');
    await tags.assign(f.id, a.id);
    await expectLater(
      tags.rename(a.id, 'B'),
      throwsA(isA<NameConflictException>()),
    );
    expect((await tags.rename(a.id, 'A2')).name, 'A2');
    await tags.delete(a.id);
    expect(await tags.tagsOf(f.id), isEmpty);
    expect(await h.files.get(f.id), isNotNull);
    await expectLater(tags.delete(a.id), throwsA(isA<NotFoundException>()));
  });

  test('assign to unknown file or tag fails', () async {
    final t = await tags.ensure('t');
    await expectLater(
      tags.assign('nope', t.id),
      throwsA(isA<NotFoundException>()),
    );
    final f = await h.addFile('a');
    await expectLater(
      tags.assign(f.id, 'nope'),
      throwsA(isA<NotFoundException>()),
    );
  });

  test('forgetting a file removes its tag links', () async {
    final f = await h.addFile('a');
    final t = await tags.ensure('t');
    await tags.assign(f.id, t.id);
    await h.files.forget(f.id);
    expect((await tags.all()).single.fileCount, 0);
  });
}
