import 'dart:io';

import 'package:cloudora/data/db/account_binding.dart';
import 'package:cloudora/data/db/cloudora_database.dart';
import 'package:cloudora/domain/index/index_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/index_harness.dart';

void main() {
  late Directory dir;
  late String path;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cloudora-db');
    path = '${dir.path}/index.db';
  });
  tearDown(() => dir.delete(recursive: true));

  List<String> corrupt() => [
    for (final f in dir.listSync())
      if (f.path.contains('.corrupt-')) f.path,
  ];

  test('a healthy database opens without recovery and keeps its data', () {
    final first = CloudoraDatabase.openRecovering(path);
    expect(first.recovered, isFalse);
    first.db.raw.execute("INSERT INTO meta(key, value) VALUES('k', 'v')");
    first.db.close();
    final again = CloudoraDatabase.openRecovering(path);
    expect(again.recovered, isFalse);
    expect(again.db.raw.select('SELECT value FROM meta').first['value'], 'v');
    again.db.close();
  });

  test('a file that is not a database is moved aside and replaced', () {
    File(path).writeAsStringSync('this is definitely not sqlite' * 50);
    final r = CloudoraDatabase.openRecovering(path);
    expect(r.recovered, isTrue);
    expect(r.db.schemaVersion, CloudoraDatabase.currentVersion);
    expect(corrupt(), hasLength(1));
    expect(File(corrupt().single).readAsStringSync(), startsWith('this is'));
    r.db.close();
  });

  test('a newer-schema database is refused and left untouched', () {
    final raw = sqlite3.open(path)
      ..execute('PRAGMA user_version = ${CloudoraDatabase.currentVersion + 1}')
      ..close();
    expect(raw, isNotNull);
    expect(
      () => CloudoraDatabase.openRecovering(path),
      throwsA(isA<IndexFormatException>()),
    );
    expect(corrupt(), isEmpty);
    expect(File(path).existsSync(), isTrue);
  });

  test('only the three newest quarantined copies are kept', () {
    for (var i = 0; i < 5; i++) {
      File(path).writeAsStringSync('garbage $i' * 100);
      CloudoraDatabase.openRecovering(path).db.close();
      File(path).deleteSync();
      for (final s in ['-wal', '-shm']) {
        final f = File('$path$s');
        if (f.existsSync()) f.deleteSync();
      }
    }
    expect(corrupt().length, lessThanOrEqualTo(3));
  });

  group('account binding', () {
    late IndexHarness h;
    setUp(() => h = IndexHarness());
    tearDown(() => h.dispose());

    Future<Map<String, dynamic>> me(int id) async => {
      '@type': 'user',
      'id': id,
    };

    test('first sign-in binds without clearing existing data', () async {
      await h.addFile('a.txt');
      expect(await bindIndexToAccount(h.db, (_) => me(7)), isFalse);
      expect(await h.db.read(accountKey), '7');
      expect(await h.files.all(), hasLength(1));
    });

    test('the same account keeps its index', () async {
      await bindIndexToAccount(h.db, (_) => me(7));
      await h.addFile('a.txt');
      expect(await bindIndexToAccount(h.db, (_) => me(7)), isFalse);
      expect(await h.files.all(), hasLength(1));
    });

    test('a different account starts from a clean index', () async {
      await bindIndexToAccount(h.db, (_) => me(7));
      await h.folders.create(name: 'old');
      await h.addFile('a.txt');
      await h.db.write('storage_chat_id', '-100');
      expect(await bindIndexToAccount(h.db, (_) => me(8)), isTrue);
      expect(await h.files.all(), isEmpty);
      expect(await h.folders.all(), isEmpty);
      expect(await h.db.read('storage_chat_id'), isNull);
      expect(await h.db.read(accountKey), '8');
    });

    test('an unreachable account changes nothing', () async {
      await bindIndexToAccount(h.db, (_) => me(7));
      await h.addFile('a.txt');
      expect(
        await bindIndexToAccount(h.db, (_) => throw StateError('offline')),
        isFalse,
      );
      expect(await h.files.all(), hasLength(1));
      expect(await h.db.read(accountKey), '7');
    });
  });
}
