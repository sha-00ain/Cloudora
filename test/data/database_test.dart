import 'dart:io';

import 'package:cloudora/data/db/cloudora_database.dart';
import 'package:cloudora/domain/index/index_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('a new database is created at the current schema version', () {
    final db = CloudoraDatabase.inMemory();
    addTearDown(db.close);
    expect(db.schemaVersion, CloudoraDatabase.currentVersion);
    final tables = db.raw
        .select("SELECT name FROM sqlite_master WHERE type = 'table'")
        .map((r) => r['name'])
        .toSet();
    expect(tables, containsAll(<String>['folders', 'files', 'meta']));
  });

  test('foreign keys are enforced', () {
    final db = CloudoraDatabase.inMemory();
    addTearDown(db.close);
    expect(
      () => db.raw.execute(
        "INSERT INTO folders VALUES('x', 'missing-parent', 'n', 1, 1)",
      ),
      throwsA(isA<SqliteException>()),
    );
  });

  test('meta values are written, overwritten and read back', () async {
    final db = CloudoraDatabase.inMemory();
    addTearDown(db.close);
    expect(await db.read('k'), isNull);
    await db.write('k', 'one');
    await db.write('k', 'two');
    expect(await db.read('k'), 'two');
  });

  test('a failed transaction rolls back completely', () {
    final db = CloudoraDatabase.inMemory();
    addTearDown(db.close);
    expect(
      () => db.transaction(() {
        db.raw.execute("INSERT INTO meta VALUES('a', '1')");
        throw StateError('boom');
      }),
      throwsStateError,
    );
    expect(db.raw.select('SELECT * FROM meta'), isEmpty);
  });

  group('file database', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('cloudora_db_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('data survives closing and reopening; migration is not re-run', () {
      final path = p.join(dir.path, 'index.db');
      final first = CloudoraDatabase.open(path);
      first.raw.execute("INSERT INTO meta VALUES('k', 'v')");
      first.close();

      final second = CloudoraDatabase.open(path);
      addTearDown(second.close);
      expect(second.schemaVersion, CloudoraDatabase.currentVersion);
      expect(second.raw.select('SELECT value FROM meta').first['value'], 'v');
    });

    test('a database from a newer app version is refused untouched', () {
      final path = p.join(dir.path, 'future.db');
      final raw = sqlite3.open(path);
      raw.execute(
        'PRAGMA user_version = ${CloudoraDatabase.currentVersion + 1}',
      );
      raw.close();

      expect(
        () => CloudoraDatabase.open(path),
        throwsA(isA<IndexFormatException>()),
      );
      final check = sqlite3.open(path);
      addTearDown(check.close);
      expect(
        check.select('PRAGMA user_version').first['user_version'],
        CloudoraDatabase.currentVersion + 1,
      );
      expect(
        check.select("SELECT name FROM sqlite_master WHERE name = 'files'"),
        isEmpty,
      );
    });

    test('a database at version 0 with no tables is upgraded', () {
      final path = p.join(dir.path, 'empty.db');
      sqlite3.open(path).close();
      final db = CloudoraDatabase.open(path);
      addTearDown(db.close);
      expect(db.schemaVersion, CloudoraDatabase.currentVersion);
    });
  });
}
