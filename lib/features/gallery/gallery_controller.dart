import 'package:flutter/foundation.dart';

import '../../domain/backup/backup_models.dart';
import '../../domain/backup/backup_service.dart';
import '../../domain/gallery/gallery_models.dart';
import '../../domain/gallery/media_scanner.dart';
import '../../domain/index/index_models.dart';

enum GalleryFilter { all, photos, videos, favorites, notBackedUp, backedUp }

/// State of the Gallery tab: the device's photos and videos, which of them
/// are already in the cloud, selection, search and favourites.
class GalleryController extends ChangeNotifier {
  GalleryController({
    required this.scanner,
    required this.store,
    required this.service,
    required this.prefs,
    required this.loadCloud,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final MediaScanner scanner;
  final BackupStore store;
  final BackupService service;
  final GalleryPrefs prefs;

  /// Photos and videos already in the Drive index.
  final Future<List<FileRecord>> Function() loadCloud;
  final DateTime Function() _clock;

  bool loading = true;
  List<DeviceMedia> items = const [];
  List<DeviceMedia> _allItems = const [];
  Set<String> _hidden = const {};

  /// Items hidden in the Vault (by backup key): left out of every view.
  void setHidden(Set<String> keys) {
    if (keys.length == _hidden.length && keys.containsAll(_hidden)) return;
    _hidden = keys;
    _applyHidden();
    _notify();
  }

  void _applyHidden() {
    items = [
      for (final m in _allItems)
        if (!_hidden.contains(m.backupKey)) m,
    ];
    _selected.removeWhere(_hidden.contains);
  }

  List<FileRecord> cloud = const [];
  Set<String> _done = {};
  Set<String> _favorites = {};
  final Set<String> _selected = {};
  GalleryFilter filter = GalleryFilter.all;
  String query = '';
  bool _disposed = false;

  Set<String> get selectedKeys => Set.unmodifiable(_selected);
  bool get selecting => _selected.isNotEmpty;

  Future<void> refresh() async {
    loading = true;
    _notify();
    try {
      final results = await Future.wait([
        scanner.scan(),
        store.loadDone(),
        prefs.loadFavorites(),
        loadCloud().catchError((Object _) => <FileRecord>[]),
      ]);
      _allItems = results[0] as List<DeviceMedia>;
      _applyHidden();
      _done = results[1] as Set<String>;
      _favorites = results[2] as Set<String>;
      cloud = results[3] as List<FileRecord>;
    } on Object {
      items = const [];
    }
    loading = false;
    _notify();
  }

  bool isBackedUp(DeviceMedia m) => _done.contains(m.backupKey);
  bool isFavorite(DeviceMedia m) => _favorites.contains(m.backupKey);

  int get notBackedUpCount => [
    for (final m in items)
      if (!isBackedUp(m)) m,
  ].length;

  /// Items passing the current filter and search.
  List<DeviceMedia> get visible => [
    for (final m in items)
      if (_passes(m) && GalleryLogic.matches(m, query)) m,
  ];

  bool _passes(DeviceMedia m) => switch (filter) {
    GalleryFilter.all => true,
    GalleryFilter.photos => m.kind == MediaKind.photo,
    GalleryFilter.videos => m.kind == MediaKind.video,
    GalleryFilter.favorites => isFavorite(m),
    GalleryFilter.notBackedUp => !isBackedUp(m),
    GalleryFilter.backedUp => isBackedUp(m),
  };

  List<GallerySection> get sections => GalleryLogic.groupByDay(visible);

  List<DeviceMedia> get memories => GalleryLogic.onThisDay(items, _clock());

  /// Cloud photos/videos that have no matching file on this device (same
  /// name and size). Shown only without a filter or search.
  List<FileRecord> get cloudOnly {
    if (filter != GalleryFilter.all &&
        filter != GalleryFilter.photos &&
        filter != GalleryFilter.videos) {
      return const [];
    }
    // Hidden items still count as present, so they do not reappear as
    // "cloud only".
    final local = {for (final m in _allItems) '${m.name}|${m.size}'};
    final q = query.trim().toLowerCase();
    return [
      for (final f in cloud)
        if (!local.contains('${f.name}|${f.size}') &&
            (q.isEmpty || f.name.toLowerCase().contains(q)))
          f,
    ];
  }

  void setFilter(GalleryFilter f) {
    filter = f;
    _notify();
  }

  void setQuery(String q) {
    query = q;
    _notify();
  }

  // ------------------------------------------------------------ selection

  bool isSelected(DeviceMedia m) => _selected.contains(m.backupKey);

  void toggleSelected(DeviceMedia m) {
    if (!_selected.remove(m.backupKey)) _selected.add(m.backupKey);
    _notify();
  }

  void clearSelection() {
    _selected.clear();
    _notify();
  }

  void selectAllVisible() {
    _selected.addAll([for (final m in visible) m.backupKey]);
    _notify();
  }

  // -------------------------------------------------------------- actions

  Future<void> toggleFavorite(DeviceMedia m) async {
    if (!_favorites.remove(m.backupKey)) _favorites.add(m.backupKey);
    _notify();
    await prefs.saveFavorites(_favorites);
  }

  /// Backs up the selected items (or [only], e.g. from the viewer). Returns
  /// how many were queued.
  Future<int> backUp({List<DeviceMedia>? only}) async {
    final targets =
        only ??
        [
          for (final m in items)
            if (_selected.contains(m.backupKey)) m,
        ];
    final queued = await service.backUpFiles([
      for (final m in targets)
        (
          path: m.path,
          folder: m.folder.isEmpty ? 'Gallery' : m.folder,
          key: m.backupKey,
        ),
    ]);
    _done = await store.loadDone();
    _selected.clear();
    _notify();
    return queued;
  }

  /// Backs up everything that is not backed up yet.
  Future<int> backUpAllNew() => backUp(
    only: [
      for (final m in items)
        if (!isBackedUp(m)) m,
    ],
  );

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
