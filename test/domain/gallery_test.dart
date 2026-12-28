import 'dart:io';

import 'package:cloudora/data/io/device_media_scanner.dart';
import 'package:cloudora/domain/backup/backup_models.dart';
import 'package:cloudora/domain/backup/backup_service.dart';
import 'package:cloudora/domain/gallery/gallery_models.dart';
import 'package:cloudora/domain/gallery/media_scanner.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/domain/transfers/transfer_models.dart';
import 'package:cloudora/features/gallery/gallery_controller.dart';
import 'package:flutter_test/flutter_test.dart';

DeviceMedia _m(
  String path,
  DateTime when, {
  MediaKind kind = MediaKind.photo,
  int size = 10,
}) => DeviceMedia(path: path, kind: kind, size: size, modified: when);

class _MemStore implements BackupStore {
  final done = <String>{};
  @override
  Future<BackupConfig> loadConfig() async => const BackupConfig();
  @override
  Future<void> saveConfig(BackupConfig c) async {}
  @override
  Future<Set<String>> loadDone() async => {...done};
  @override
  Future<void> addDone(Iterable<String> keys) async => done.addAll(keys);
  @override
  Future<void> clearDone() async => done.clear();
}

class _Scanner implements MediaScanner {
  _Scanner(this.items);
  final List<DeviceMedia> items;
  @override
  List<String> get roots => const [];
  @override
  Future<List<DeviceMedia>> scan() async => items;
}

class _Prefs implements GalleryPrefs {
  Set<String> favs = {};
  @override
  Future<Set<String>> loadFavorites() async => favs;
  @override
  Future<void> saveFavorites(Set<String> keys) async => favs = {...keys};
}

void main() {
  group('GalleryLogic', () {
    test('kindOf', () {
      expect(GalleryLogic.kindOf('/a/b.JPG'), MediaKind.photo);
      expect(GalleryLogic.kindOf('/a/b.mp4'), MediaKind.video);
      expect(GalleryLogic.kindOf('/a/b.txt'), isNull);
      expect(GalleryLogic.kindOf('/a/noext'), isNull);
    });

    test('groupByDay is newest first with one section per day', () {
      final items = [
        _m('/x/Camera/a.jpg', DateTime(2026, 11, 7, 10)),
        _m('/x/Camera/b.jpg', DateTime(2026, 11, 7, 18)),
        _m('/x/Camera/c.jpg', DateTime(2026, 11, 5, 9)),
      ];
      final s = GalleryLogic.groupByDay(items);
      expect(s.map((e) => e.day), [
        DateTime(2026, 11, 7),
        DateTime(2026, 11, 5),
      ]);
      expect(s.first.items.map((e) => e.name), ['b.jpg', 'a.jpg']);
    });

    test('albums, memories and search', () {
      final items = [
        _m('/x/Camera/a.jpg', DateTime(2024, 11, 7)),
        _m('/x/Camera/b.jpg', DateTime(2026, 11, 7)),
        _m('/x/Screenshots/s.png', DateTime(2025, 1, 2)),
      ];
      final albums = GalleryLogic.albumsOf(items);
      expect(albums.first.name, 'Camera');
      expect(albums.first.items.length, 2);
      expect(
        GalleryLogic.onThisDay(items, DateTime(2026, 11, 7)).map((m) => m.name),
        ['a.jpg'],
      );
      expect(GalleryLogic.matches(items[2], 'screen'), isTrue);
      expect(GalleryLogic.matches(items[2], '2025-01'), isTrue);
      expect(GalleryLogic.matches(items[2], 'zzz'), isFalse);
    });

    test('backupKey equals the backup ledger key', () {
      final t = DateTime(2026, 1, 1);
      final m = _m('/x/a.jpg', t, size: 5);
      expect(
        m.backupKey,
        BackupService.keyFor(
          path: '/x/a.jpg',
          size: 5,
          modifiedMillis: t.millisecondsSinceEpoch,
        ),
      );
    });
  });

  test('IoMediaScanner finds media and skips hidden folders', () async {
    final root = Directory.systemTemp.createTempSync('cloudora_gal_');
    addTearDown(() => root.deleteSync(recursive: true));
    void w(String rel, [String c = 'x']) {
      final f = File('${root.path}/$rel')..parent.createSync(recursive: true);
      f.writeAsStringSync(c);
    }

    w('DCIM/Camera/a.jpg');
    w('DCIM/Camera/v.mp4');
    w('DCIM/.thumbnails/t.jpg');
    w('DCIM/Camera/.trashed-1-b.jpg');
    w('DCIM/Camera/notes.txt');
    w('DCIM/Camera/empty.jpg', '');
    final found = await IoMediaScanner([
      '${root.path}/DCIM',
      '${root.path}/nope',
    ]).scan();
    expect(found.map((m) => m.name).toSet(), {'a.jpg', 'v.mp4'});
    expect(found.firstWhere((m) => m.name == 'v.mp4').kind, MediaKind.video);
  });

  group('BackupService.backUpFiles', () {
    test('queues, records in the ledger, keeps failures out', () async {
      final store = _MemStore();
      final queued = <String>[];
      final svc = BackupService(
        store: store,
        ensureFolder: (s) async => s.join('/'),
        enqueue: (path, folder) async {
          if (path.contains('bad')) throw StateError('x');
          if (path.contains('dup')) throw DuplicateTransferException('t1');
          queued.add('$path -> $folder');
        },
      );
      final n = await svc.backUpFiles([
        (path: '/c/a.jpg', folder: 'Camera', key: 'ka'),
        (path: '/c/bad.jpg', folder: 'Camera', key: 'kb'),
        (path: '/c/dup.jpg', folder: 'Camera', key: 'kd'),
      ]);
      expect(n, 2);
      expect(queued, ['/c/a.jpg -> Backups/Camera']);
      expect(store.done, {'ka', 'kd'});
    });
  });

  group('GalleryController', () {
    late _MemStore store;
    late _Prefs prefs;
    late List<String> queued;
    late List<DeviceMedia> items;

    GalleryController make({List<FileRecord> cloud = const []}) =>
        GalleryController(
          scanner: _Scanner(items),
          store: store,
          prefs: prefs,
          loadCloud: () async => cloud,
          clock: () => DateTime(2026, 11, 7),
          service: BackupService(
            store: store,
            ensureFolder: (s) async => s.join('/'),
            enqueue: (path, _) async => queued.add(path),
          ),
        );

    setUp(() {
      store = _MemStore();
      prefs = _Prefs();
      queued = [];
      items = [
        _m('/s/Camera/a.jpg', DateTime(2026, 11, 7, 9)),
        _m('/s/Camera/v.mp4', DateTime(2026, 11, 6), kind: MediaKind.video),
        _m('/s/Pictures/p.png', DateTime(2025, 11, 7)),
      ];
    });

    test('loads, filters and counts what is not backed up', () async {
      final c = make();
      await c.refresh();
      expect(c.items.length, 3);
      expect(c.notBackedUpCount, 3);
      c.setFilter(GalleryFilter.videos);
      expect(c.visible.map((m) => m.name), ['v.mp4']);
      c.setFilter(GalleryFilter.all);
      c.setQuery('pictures');
      expect(c.visible.map((m) => m.name), ['p.png']);
      expect(c.memories.map((m) => m.name), ['p.png']);
    });

    test('select, back up, and the tick appears', () async {
      final c = make();
      await c.refresh();
      c.toggleSelected(items[0]);
      expect(c.selecting, isTrue);
      final n = await c.backUp();
      expect(n, 1);
      expect(queued, ['/s/Camera/a.jpg']);
      expect(c.isBackedUp(items[0]), isTrue);
      expect(c.selecting, isFalse);
      expect(c.notBackedUpCount, 2);
      c.setFilter(GalleryFilter.notBackedUp);
      expect(c.visible.length, 2);
      c.setFilter(GalleryFilter.backedUp);
      expect(c.visible.map((m) => m.path), ['/s/Camera/a.jpg']);
    });

    test('favorites persist', () async {
      final c = make();
      await c.refresh();
      await c.toggleFavorite(items[1]);
      expect(prefs.favs, {items[1].backupKey});
      c.setFilter(GalleryFilter.favorites);
      expect(c.visible.map((m) => m.name), ['v.mp4']);
    });

    test('cloudOnly hides files that are also on the device', () async {
      final now = DateTime(2026, 1, 1);
      FileRecord rec(String name, int size) => FileRecord(
        id: name,
        folderId: null,
        name: name,
        size: size,
        mimeType: 'image/jpeg',
        remote: RemoteKey(1, name.hashCode),
        remoteUniqueId: name,
        state: FileState.present,
        createdAt: now,
        updatedAt: now,
        trashedAt: null,
      );
      final c = make(cloud: [rec('a.jpg', 10), rec('old.jpg', 99)]);
      await c.refresh();
      expect(c.cloudOnly.map((f) => f.name), ['old.jpg']);
    });
  });
}
