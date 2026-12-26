import 'dart:io';

import 'package:cloudora/data/io/file_backup_store.dart';
import 'package:cloudora/domain/backup/backup_models.dart';
import 'package:cloudora/domain/backup/backup_service.dart';
import 'package:cloudora/domain/transfers/transfer_models.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore implements BackupStore {
  BackupConfig config = const BackupConfig();
  final done = <String>{};

  @override
  Future<BackupConfig> loadConfig() async => config;
  @override
  Future<void> saveConfig(BackupConfig c) async => config = c;
  @override
  Future<Set<String>> loadDone() async => {...done};
  @override
  Future<void> addDone(Iterable<String> keys) async => done.addAll(keys);
  @override
  Future<void> clearDone() async => done.clear();
}

void main() {
  scheduleTests();
  late Directory root;
  late _MemoryStore store;
  late List<List<String>> folders;
  late List<String> queued;

  BackupService service({Future<void> Function(String, String?)? enqueue}) =>
      BackupService(
        store: store,
        minAge: Duration.zero,
        ensureFolder: (segments) async {
          folders.add(segments);
          return segments.join('/');
        },
        enqueue: enqueue ?? (path, _) async => queued.add(path),
      );

  void write(String relative, String content) {
    final f = File('${root.path}/$relative');
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(content);
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('cloudora_backup_');
    store = _MemoryStore();
    folders = [];
    queued = [];
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('does nothing while backup is off', () async {
    write('Camera/a.jpg', 'x');
    store.config = BackupConfig(folders: ['${root.path}/Camera']);
    final r = await service().scan();
    expect(r.queued, 0);
    expect(queued, isEmpty);
  });

  test('queues new files into Backups/<folder>/<subfolders>', () async {
    write('Camera/a.jpg', 'x');
    write('Camera/2026/b.jpg', 'yy');
    write('Camera/.hidden/c.jpg', 'z');
    write('Camera/empty.bin', '');
    store.config = BackupConfig(
      enabled: true,
      folders: ['${root.path}/Camera'],
    );
    final r = await service().scan();
    expect(r.queued, 2);
    expect(queued.map((p) => p.split('/').last).toSet(), {'a.jpg', 'b.jpg'});
    expect(folders.map((f) => f.join('/')).toSet(), {
      'Backups/Camera',
      'Backups/Camera/2026',
    });
  });

  test('a second scan skips what was already queued', () async {
    write('Camera/a.jpg', 'x');
    store.config = BackupConfig(
      enabled: true,
      folders: ['${root.path}/Camera'],
    );
    expect((await service().scan()).queued, 1);
    final again = await service().scan();
    expect(again.queued, 0);
    expect(again.alreadyDone, 1);
  });

  test('a changed file is queued again', () async {
    write('Camera/a.jpg', 'x');
    store.config = BackupConfig(
      enabled: true,
      folders: ['${root.path}/Camera'],
    );
    await service().scan();
    write('Camera/a.jpg', 'longer content');
    expect((await service().scan()).queued, 1);
  });

  test(
    'a duplicate in the queue is retried later, a failure is counted',
    () async {
      write('Camera/a.jpg', 'x');
      write('Camera/b.jpg', 'y');
      store.config = BackupConfig(
        enabled: true,
        folders: ['${root.path}/Camera'],
      );
      final r = await service(
        enqueue: (path, _) async {
          if (path.endsWith('a.jpg')) {
            throw const DuplicateTransferException('t1');
          }
          throw StateError('boom');
        },
      ).scan();
      expect(r.queued, 0);
      expect(r.failed, 1);
      expect(store.done, isEmpty);
    },
  );

  test('a missing folder is reported, others still run', () async {
    write('Camera/a.jpg', 'x');
    store.config = BackupConfig(
      enabled: true,
      folders: ['${root.path}/Gone', '${root.path}/Camera'],
    );
    final r = await service().scan();
    expect(r.missingFolders, 1);
    expect(r.queued, 1);
  });

  test('very recent files are left for the next scan', () async {
    write('Camera/a.jpg', 'x');
    store.config = BackupConfig(
      enabled: true,
      folders: ['${root.path}/Camera'],
    );
    final s = BackupService(
      store: store,
      minAge: const Duration(hours: 1),
      ensureFolder: (_) async => null,
      enqueue: (path, _) async => queued.add(path),
    );
    expect((await s.scan()).queued, 0);
  });

  test('baseName handles both separators', () {
    expect(BackupService.baseName('/a/b/Camera/'), 'Camera');
    expect(BackupService.baseName(r'C:\Users\me\Pictures'), 'Pictures');
  });

  test('FileBackupStore saves config and the ledger', () async {
    final s = FileBackupStore(Directory('${root.path}/state'));
    expect((await s.loadConfig()).enabled, isFalse);
    await s.saveConfig(const BackupConfig(enabled: true, folders: ['/x']));
    final c = await s.loadConfig();
    expect(c.enabled, isTrue);
    expect(c.folders, ['/x']);
    await s.addDone(['a|1|2', 'b|3|4']);
    await s.addDone(['c|5|6']);
    expect(await s.loadDone(), {'a|1|2', 'b|3|4', 'c|5|6'});
    await s.clearDone();
    expect(await s.loadDone(), isEmpty);
  });
}

void scheduleTests() {
  group('backup schedule', () {
    test('window may wrap past midnight', () {
      const c = BackupConfig(windowStartHour: 22, windowEndHour: 6);
      expect(c.allowsAt(DateTime(2026, 1, 1, 23)), isTrue);
      expect(c.allowsAt(DateTime(2026, 1, 1, 3)), isTrue);
      expect(c.allowsAt(DateTime(2026, 1, 1, 12)), isFalse);
      expect(const BackupConfig().allowsAt(DateTime(2026, 1, 1, 12)), isTrue);
    });

    test('settings survive a save and load', () {
      const c = BackupConfig(
        enabled: true,
        wifiOnly: true,
        windowStartHour: 1,
        windowEndHour: 5,
      );
      final back = BackupConfig.fromJson(c.toJson());
      expect(back.wifiOnly, isTrue);
      expect(back.windowStartHour, 1);
      expect(back.windowEndHour, 5);
      expect(back.copyWith(clearWindow: true).hasWindow, isFalse);
    });
  });
}
