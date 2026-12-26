import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/io/file_splitter.dart';
import '../../domain/cache/cache_manager.dart';
import '../../domain/connectivity/connection_monitor.dart';
import '../../domain/index/drive_overview.dart';
import '../../domain/index/file_categories.dart';
import '../../domain/index/file_query.dart';
import '../../domain/index/index_exceptions.dart';
import '../../domain/index/index_models.dart';
import '../../domain/index/tags.dart';
import '../../domain/index/trash_service.dart';
import '../../domain/preview/file_preview_service.dart';
import '../../domain/preview/share_source.dart';
import '../../domain/transfers/transfer_models.dart';
import '../../domain/transfers/transfer_summary.dart';
import '../../domain/sharing/share_models.dart';
import 'file_picker_port.dart';
import 'files_services.dart';

enum FilesStatus { loading, needsSetup, ready, error }

/// One-shot messages for the UI (shown once as a snack bar).
enum FilesNotice {
  invalidName,
  nameExists,
  notFound,
  storageNotReady,
  duplicateTransfer,
  sourceMissing,
  sourceEmpty,
  notDownloadable,
  refreshFailed,
  setupFailed,
  actionFailed,
  uploadStarted,
  downloadStarted,
  refreshed,
  movedToTrash,
  restored,
  deletedForever,
  moved,
  partialFailure,
  previewFailed,
  cacheCleared,
  cacheBusy,
  indexRecovered,
}

/// State and actions of the Files screen. Pure Dart: tested without widgets.
class FilesController extends ChangeNotifier {
  FilesController({
    required this.services,
    required this.picker,
    DateTime Function()? clock,
    this.homeEnabled = false,
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  final FilesServices services;
  final FilePickerPort picker;

  /// Shows the category home screen at the root (Drive app only).
  final bool homeEnabled;
  bool homeView = false;

  /// Files hidden in the Vault: left out of every list.
  Set<String> hidden = const {};

  /// Replaces the hidden set and reloads the current view.
  void setHidden(Set<String> ids) {
    if (ids.length == hidden.length && ids.containsAll(hidden)) return;
    hidden = ids;
    unawaited(_loadFolder());
  }

  DriveOverview overview = DriveOverview.empty;

  bool get showingHome =>
      homeEnabled && homeView && inFolderView && folderId == null;

  FilesStatus status = FilesStatus.loading;
  String? folderId;
  List<Folder> trail = const [];
  List<Folder> folders = const [];
  List<FileRecord> files = const [];
  List<Transfer> transfers = const [];
  List<StorageChatCandidate> candidates = const [];
  bool candidatesSearched = false;
  bool refreshing = false;
  bool busy = false;

  // ---- Phase 4: views, search, sort/filter, tags, selection
  /// Smart collection being shown (null = the folder tree).
  SmartCollection? collection;

  /// Tag being shown (null = none).
  String? tagId;
  String searchText = '';
  FileSort sort = FileSort.name;
  bool descending = false;
  FileCategory? categoryFilter;
  bool starredFilter = false;
  bool gridView = false;
  List<Tag> tags = const [];
  Map<String, List<Tag>> fileTags = const {};
  final Set<String> selection = <String>{};

  // ---- Phase 5: connectivity and failures
  ConnectionStatus connection = ConnectionStatus.unknown;

  /// The last refresh from Telegram failed; the saved index is shown.
  bool refreshFailed = false;
  StreamSubscription<ConnectionStatus>? _connectionSub;

  bool get offline => connection == ConnectionStatus.offline;

  bool get inFolderView =>
      collection == null && tagId == null && searchText.trim().isEmpty;
  bool get inTrash => collection == SmartCollection.trash;

  /// "Select" was tapped: tiles toggle on tap even before the first pick.
  bool selectMode = false;
  var _selectUsed = false;

  bool get selecting {
    if (selection.isNotEmpty) {
      _selectUsed = true;
      return true;
    }
    if (_selectUsed) {
      // Everything was deselected (or an action finished): leave the mode.
      selectMode = false;
      _selectUsed = false;
    }
    return selectMode;
  }

  /// Enters selection mode from the toolbar's Select button.
  void startSelecting() {
    selectMode = true;
    _selectUsed = false;
    _notify();
  }

  /// Details of the last [FilesNotice.refreshed].
  int lastAdded = 0;
  int lastMissing = 0;

  FilesNotice? _notice;
  StreamSubscription<Transfer>? _subscription;
  var _disposed = false;

  TransferSummary get transferSummary => TransferSummary.of(transfers);

  int get activeTransfers => transfers.where((t) => t.state.isActive).length;

  FilesNotice? takeNotice() {
    final n = _notice;
    _notice = null;
    return n;
  }

  void _notify([FilesNotice? notice]) {
    if (_disposed) return;
    if (notice != null) _notice = notice;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    unawaited(_connectionSub?.cancel());
    super.dispose();
  }

  // ----------------------------------------------------------------- start

  Future<void> start() async {
    status = FilesStatus.loading;
    connection = services.connection.current;
    await _connectionSub?.cancel();
    _connectionSub = services.connection.changes.listen(_onConnection);
    await _subscription?.cancel();
    try {
      await services.transfers.recover();
      _subscription = services.transfers.changes.listen(_onTransfer);
      transfers = await services.transfers.list();
      final chat = await services.remote.storedChatId();
      if (chat == null) {
        status = FilesStatus.needsSetup;
        _notify();
        return;
      }
      status = FilesStatus.ready;
      homeView = homeEnabled;
      await _loadFolder();
      if (services.indexRecovered) _notify(FilesNotice.indexRecovered);
      unawaited(refresh(quiet: true));
    } on Object {
      status = FilesStatus.error;
      _notify();
    }
  }

  /// Tries again after [FilesStatus.error].
  Future<void> retryStart() => start();

  void _onConnection(ConnectionStatus s) {
    if (_disposed) return;
    final wasOffline = offline;
    connection = s;
    notifyListeners();
    // Back online after being offline: pick up changes made elsewhere.
    if (wasOffline && s == ConnectionStatus.online) {
      unawaited(refresh(quiet: true));
    }
  }

  void _onTransfer(Transfer t) {
    if (_disposed) return;
    final next = [...transfers];
    final i = next.indexWhere((x) => x.id == t.id);
    if (i >= 0) {
      next[i] = t;
    } else {
      next.insert(0, t);
    }
    transfers = next;
    notifyListeners();
    if (t.kind == TransferKind.upload && t.state == TransferState.succeeded) {
      unawaited(_loadFolder());
    }
  }

  // ----------------------------------------------------------------- setup

  Future<void> setupChannel() async {
    if (busy) return;
    busy = true;
    _notify();
    try {
      await services.remote.createStorageChat();
      status = FilesStatus.ready;
      busy = false;
      await _loadFolder();
      unawaited(refresh(quiet: true));
    } on Object {
      busy = false;
      _notify(FilesNotice.setupFailed);
    }
  }

  Future<void> findExistingChannels() async {
    if (busy) return;
    busy = true;
    _notify();
    try {
      candidates = await services.remote.discoverCandidates();
      candidatesSearched = true;
      busy = false;
      _notify();
    } on Object {
      busy = false;
      _notify(FilesNotice.setupFailed);
    }
  }

  Future<void> adoptChannel(int chatId) async {
    if (busy) return;
    busy = true;
    _notify();
    try {
      await services.remote.adoptStorageChat(chatId);
      status = FilesStatus.ready;
      busy = false;
      await _loadFolder();
      unawaited(refresh(quiet: true));
    } on Object {
      busy = false;
      _notify(FilesNotice.setupFailed);
    }
  }

  // ------------------------------------------------------------ navigation

  /// Back to the category home screen.
  Future<void> goHome() async {
    homeView = homeEnabled;
    folderId = null;
    collection = null;
    tagId = null;
    searchText = '';
    selection.clear();
    await _loadFolder();
  }

  Future<DriveOverview> _computeOverview() async {
    final now = _clock();
    final all = await services.files.query(
      const FileQuery(anyFolder: true, limit: 1000000),
    );
    final counts = <SmartCollection, int>{};
    for (final s in SmartCollection.values) {
      if (s == SmartCollection.missing) continue;
      counts[s] = await services.files.count(s.toQuery(now));
    }
    final recent = [
      for (final f in await services.files.query(
        SmartCollection.recent.toQuery(now).copyWith(limit: 30),
      ))
        if (!hidden.contains(f.id)) f,
    ].take(6).toList();
    return DriveOverview(
      totalFiles: all.length,
      totalBytes: all.fold(0, (sum, f) => sum + f.size),
      counts: counts,
      recent: recent,
    );
  }

  Future<void> openFolder(String? id) async {
    homeView = false;
    folderId = id;
    collection = null;
    tagId = null;
    searchText = '';
    selection.clear();
    await _loadFolder();
  }

  Future<void> goUp() async {
    final parent = trail.length >= 2 ? trail[trail.length - 2].id : null;
    await openFolder(parent);
  }

  Future<void> _loadFolder() async {
    try {
      var id = folderId;
      var path = <Folder>[];
      if (id != null) {
        var cursor = await services.folders.get(id);
        if (cursor == null) {
          id = null; // current folder vanished
        }
        while (cursor != null) {
          path.insert(0, cursor);
          final parent = cursor.parentId;
          cursor = parent == null ? null : await services.folders.get(parent);
        }
      }
      folderId = id;
      final folderView = inFolderView;
      trail = folderView ? path : const [];
      folders = folderView ? await services.folders.children(id) : const [];
      files = [
        for (final f in await services.files.query(_currentQuery()))
          if (!hidden.contains(f.id)) f,
      ];
      tags = await services.tags.all();
      if (showingHome) overview = await _computeOverview();
      fileTags = await services.tags.tagsOfFiles([for (final f in files) f.id]);
      final present = {for (final f in files) f.id};
      selection.removeWhere((x) => !present.contains(x));
    } on Object {
      _notify(FilesNotice.actionFailed);
      return;
    }
    _notify();
  }

  FileQuery _currentQuery() {
    final text = searchText.trim();
    FileQuery base;
    if (collection != null) {
      base = collection!.toQuery(_clock(), text: text);
      // Collections that define their own order keep it until the user sorts.
      if (collection != SmartCollection.recent || sort != FileSort.name) {
        base = base.copyWith(sort: sort, descending: descending);
      }
    } else if (tagId != null) {
      base = FileQuery(
        anyFolder: true,
        tagId: tagId,
        text: text,
        sort: sort,
        descending: descending,
      );
    } else if (text.isNotEmpty) {
      base = FileQuery(
        anyFolder: true,
        text: text,
        sort: sort,
        descending: descending,
      );
    } else {
      base = FileQuery(folderId: folderId, sort: sort, descending: descending);
    }
    if (categoryFilter != null && collection != SmartCollection.trash) {
      base = base.copyWith(category: categoryFilter);
    }
    if (starredFilter) base = base.copyWith(starredOnly: true);
    return base;
  }

  // ------------------------------------------------- views, search, sort

  Future<void> showCollection(SmartCollection? c) async {
    homeView = false;
    collection = c;
    tagId = null;
    searchText = '';
    selection.clear();
    await _loadFolder();
  }

  Future<void> showTag(String? id) async {
    homeView = false;
    tagId = id;
    collection = null;
    searchText = '';
    selection.clear();
    await _loadFolder();
  }

  Future<void> search(String text) async {
    searchText = text;
    await _loadFolder();
  }

  Future<void> setSort(FileSort value, {bool? desc}) async {
    if (value == sort && desc == null) {
      descending = !descending;
    } else {
      sort = value;
      descending =
          desc ?? (value == FileSort.recent || value == FileSort.added);
    }
    await _loadFolder();
  }

  Future<void> setCategoryFilter(FileCategory? c) async {
    categoryFilter = c;
    await _loadFolder();
  }

  Future<void> setStarredFilter(bool on) async {
    starredFilter = on;
    await _loadFolder();
  }

  void toggleGrid() {
    gridView = !gridView;
    _notify();
  }

  // ------------------------------------------------------------- stars/tags

  Future<void> toggleStar(FileRecord f) =>
      _guard(() => services.files.setStarred(f.id, !f.starred));

  Future<void> setStarredSelected(bool value) async {
    final ids = selection.toList();
    await _guard(() async {
      for (final id in ids) {
        await services.files.setStarred(id, value);
      }
    });
  }

  Future<void> addTagToSelected(String name) async {
    final ids = selection.toList();
    await _guard(() async {
      final tag = await services.tags.ensure(name);
      for (final id in ids) {
        await services.tags.assign(id, tag.id);
      }
    });
  }

  Future<void> addTag(String fileId, String name) => _guard(() async {
    final tag = await services.tags.ensure(name);
    await services.tags.assign(fileId, tag.id);
  });

  Future<void> removeTag(String fileId, String tagId) =>
      _guard(() => services.tags.unassign(fileId, tagId));

  Future<void> renameTag(String id, String name) =>
      _guard(() => services.tags.rename(id, name));

  Future<void> deleteTag(String id) async {
    if (tagId == id) tagId = null;
    await _guard(() => services.tags.delete(id));
  }

  // -------------------------------------------------------------- selection

  void toggleSelected(String id) {
    if (!selection.remove(id)) selection.add(id);
    _notify();
  }

  void selectAll() {
    selection
      ..clear()
      ..addAll(files.map((f) => f.id));
    _notify();
  }

  void clearSelection() {
    selection.clear();
    selectMode = false;
    _selectUsed = false;
    _notify();
  }

  List<FileRecord> get selectedFiles =>
      files.where((f) => selection.contains(f.id)).toList();

  // ------------------------------------------------- batch: trash/move/etc.

  Future<void> _batch(
    Future<BatchResult> Function(List<String> ids) op,
    FilesNotice success,
  ) async {
    final ids = selection.toList();
    if (ids.isEmpty) return;
    BatchResult result;
    try {
      result = await op(ids);
    } on Object {
      _notify(FilesNotice.actionFailed);
      return;
    }
    selection.removeAll(result.done);
    await _loadFolder();
    _notify(result.hasFailures ? FilesNotice.partialFailure : success);
  }

  Future<void> trashSelected() =>
      _batch((ids) => services.trash.trash(ids), FilesNotice.movedToTrash);

  Future<void> restoreSelected() =>
      _batch((ids) => services.trash.restore(ids), FilesNotice.restored);

  /// Permanently deletes the selected trashed files from Telegram. The UI must
  /// confirm first.
  Future<void> purgeSelected() => _batch(
    (ids) => services.trash.purgeFromTelegram(ids),
    FilesNotice.deletedForever,
  );

  Future<void> emptyTrash() async {
    selection.clear();
    try {
      final r = await services.trash.emptyTrash();
      await _loadFolder();
      _notify(
        r.hasFailures ? FilesNotice.partialFailure : FilesNotice.deletedForever,
      );
    } on Object {
      _notify(FilesNotice.actionFailed);
    }
  }

  Future<void> forgetSelectedMissing() => _batch(
    (ids) => services.trash.forgetMissing(ids),
    FilesNotice.deletedForever,
  );

  Future<void> moveSelected(String? targetFolderId) async {
    final ids = selection.toList();
    final done = <String>[];
    var failed = false;
    for (final id in ids) {
      try {
        await services.files.move(id, folderId: targetFolderId);
        done.add(id);
      } on Object {
        failed = true;
      }
    }
    selection.removeAll(done);
    await _loadFolder();
    _notify(failed ? FilesNotice.partialFailure : FilesNotice.moved);
  }

  Future<List<Folder>> allFolders() => services.folders.all();

  /// Removes index rows of files that are missing on Telegram. Nothing on
  /// Telegram changes.
  Future<BatchResult> forgetMissingFiles(List<String> ids) async {
    try {
      final r = await services.trash.forgetMissing(ids);
      await _loadFolder();
      return r;
    } on Object {
      _notify(FilesNotice.actionFailed);
      return const BatchResult();
    }
  }

  /// Re-reads the open folder from the local index.
  Future<void> reloadFolder() => _loadFolder();

  /// Every file record, for the analytics and duplicate pages.
  Future<List<FileRecord>> allRecords() => services.files.all();

  /// Moves [ids] to the local trash (Telegram messages are not touched).
  Future<BatchResult> trashIds(List<String> ids) async {
    try {
      final r = await services.trash.trash(ids);
      selection.removeAll(r.done);
      await _loadFolder();
      _notify(
        r.hasFailures ? FilesNotice.partialFailure : FilesNotice.movedToTrash,
      );
      return r;
    } on Object {
      _notify(FilesNotice.actionFailed);
      return const BatchResult();
    }
  }

  /// Renames each `id -> newName`; failures are reported, not thrown.
  Future<BatchResult> renameMany(Map<String, String> names) async {
    final done = <String>[];
    final failed = <String, Object>{};
    for (final e in names.entries) {
      try {
        await services.files.rename(e.key, e.value);
        done.add(e.key);
      } on Object catch (err) {
        failed[e.key] = err;
      }
    }
    selection.clear();
    await _loadFolder();
    // The rename page reports the result itself; only failures need a notice.
    _notify(failed.isEmpty ? null : FilesNotice.partialFailure);
    return BatchResult(done: done, failed: failed);
  }

  // ------------------------------------------------- queue controls (P23)

  static const parallelKey = 'transfer_parallel';

  /// Whether new transfers are held back. Running ones are not interrupted.
  bool get queuePaused => services.transfers.paused;

  void setQueuePaused(bool value) {
    services.transfers.paused = value;
    notifyListeners();
  }

  static const wifiOnlyKey = 'transfer_wifi_only';

  /// Null when this device cannot tell Wi-Fi from mobile data.
  bool get wifiOnlyAvailable => services.wifiGuard != null;
  bool get wifiOnly => services.wifiGuard?.enabled ?? false;

  /// True while queued transfers wait for Wi-Fi.
  bool get waitingForWifi => services.wifiGuard?.waiting ?? false;

  Future<void> setWifiOnly(bool value) async {
    final g = services.wifiGuard;
    if (g == null) return;
    await g.setEnabled(value);
    notifyListeners();
    try {
      await services.meta?.write(wifiOnlyKey, value ? '1' : '0');
    } on Object {
      // Applies for this session even when it cannot be saved.
    }
  }

  int get parallelLimit => services.transfers.maxConcurrent;

  Future<void> setParallelLimit(int value) async {
    services.transfers.maxConcurrent = value;
    notifyListeners();
    try {
      await services.meta?.write(
        parallelKey,
        '${services.transfers.maxConcurrent}',
      );
    } on Object {
      // Applies for this session even when it cannot be saved.
    }
  }

  Future<void> downloadSelected() async {
    final list = selectedFiles;
    selection.clear();
    for (final f in list) {
      await download(f);
    }
  }

  // ---------------------------------------------------------------- preview

  /// Technical reason of the last failed preview (shown in the viewer).
  String? previewError;

  /// Prepares a preview. Returns null (and a notice) on failure.
  /// Opens a streaming handle for a download link; null when unavailable.
  Future<ShareSource?> shareStream(FileRecord f) async {
    try {
      return await services.previews.openShare(f);
    } on Object {
      return null;
    }
  }

  Future<FilePreview?> openPreview(FileRecord f) async {
    previewError = null;
    try {
      final preview = await services.previews.open(f);
      if (preview.kind != PreviewKind.unsupported &&
          preview.kind != PreviewKind.tooLarge) {
        await _loadFolder(); // "Recent" changed
      }
      return preview;
    } on Object catch (e) {
      final text = '${e.runtimeType}: $e';
      previewError = text.length > 300 ? text.substring(0, 300) : text;
      _notify(FilesNotice.previewFailed);
      return null;
    }
  }

  // ------------------------------------------------------------------ share

  /// Whether this build can send files to other chats.
  bool get canShare => services.sharing != null;

  /// Chats a selection can be sent to. Empty on failure (see [shareFailed]).
  Future<List<ShareTarget>> shareTargets() async {
    final s = services.sharing;
    if (s == null) return const [];
    return s.targets();
  }

  /// Sends the chosen files and folders (folders include everything inside)
  /// to [targets]. Never changes the drive. Returns null on an unexpected
  /// error.
  Future<ShareOutcome?> share({
    List<String> fileIds = const [],
    List<String> folderIds = const [],
    required List<ShareTarget> targets,
  }) async {
    final s = services.sharing;
    if (s == null) return null;
    try {
      return await s.share(
        fileIds: fileIds,
        folderIds: folderIds,
        targets: targets,
      );
    } on Object {
      return null;
    }
  }

  // ------------------------------------------------------------------ cache

  Future<CacheStats?> cacheStats() async {
    try {
      return await services.cache.stats();
    } on Object {
      return null;
    }
  }

  /// Clears Telegram's cache. Refused while transfers are running.
  Future<CacheStats?> clearCache() async {
    if (activeTransfers > 0) {
      _notify(FilesNotice.cacheBusy);
      return null;
    }
    try {
      final freed = await services.cache.clear();
      _notify(FilesNotice.cacheCleared);
      return freed;
    } on Object {
      _notify(FilesNotice.actionFailed);
      return null;
    }
  }

  // --------------------------------------------------------------- refresh

  /// Reads the storage channel and brings the index up to date. Never deletes
  /// anything on Telegram or locally.
  Future<void> refresh({bool quiet = false}) async {
    if (refreshing || status != FilesStatus.ready) return;
    refreshing = true;
    _notify();
    try {
      final listing = await services.remote.listAll();
      final report = await services.reconciler.reconcile(listing);
      // Chats the user imported from are read again; a failure there must not
      // fail the refresh of the Drive itself.
      try {
        await services.imports?.scanAll();
      } on Object {
        // keep going
      }
      lastAdded = report.added;
      lastMissing = report.markedMissing;
      refreshing = false;
      refreshFailed = false;
      await _loadFolder();
      if (!quiet) _notify(FilesNotice.refreshed);
    } on StorageChatMissingException {
      refreshing = false;
      refreshFailed = false;
      status = FilesStatus.needsSetup;
      _notify(quiet ? null : FilesNotice.setupFailed);
    } on Object {
      refreshing = false;
      refreshFailed = true;
      _notify(quiet ? null : FilesNotice.refreshFailed);
    }
  }

  // ---------------------------------------------------------- folder & file

  FilesNotice _noticeFor(Object e) => switch (e) {
    InvalidNameException() => FilesNotice.invalidName,
    NameConflictException() => FilesNotice.nameExists,
    NotFoundException() => FilesNotice.notFound,
    InvalidMoveException() => FilesNotice.actionFailed,
    _ => FilesNotice.actionFailed,
  };

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      _notify(_noticeFor(e));
      return;
    }
    await _loadFolder();
  }

  Future<void> createFolder(String name) =>
      _guard(() => services.folders.create(parentId: folderId, name: name));

  Future<void> renameFolder(String id, String name) =>
      _guard(() => services.folders.rename(id, name));

  Future<void> removeFolder(String id, FolderRemoval mode) =>
      _guard(() => services.folders.remove(id, mode: mode));

  Future<void> renameFile(String id, String name) =>
      _guard(() => services.files.rename(id, name));

  Future<void> trashFile(String id) => _guard(() => services.files.trash(id));

  Future<void> restoreFile(String id) =>
      _guard(() => services.files.restore(id));

  // -------------------------------------------------------------- transfers

  Future<void> pickAndUpload() async {
    if (status != FilesStatus.ready) return;
    final List<String> paths;
    try {
      paths = await picker.pickFiles();
    } on Object {
      _notify(FilesNotice.actionFailed);
      return;
    }
    await uploadPaths(paths);
  }

  /// Queues uploads for local files: from the picker, a drag-and-drop onto the
  /// window, or the Android share sheet. Goes into the folder being shown.
  Future<void> uploadPaths(List<String> paths) =>
      _enqueueAll(paths, () async => inFolderView ? folderId : null);

  /// Uploads local files into a named Drive folder (created when missing),
  /// e.g. "From chat" for files saved from a conversation.
  Future<void> uploadPathsToFolder(List<String> paths, List<String> segments) =>
      _enqueueAll(paths, () => services.folders.ensurePath(segments));

  Future<void> _enqueueAll(
    List<String> paths,
    Future<String?> Function() target,
  ) async {
    if (paths.isEmpty) return;
    if (status != FilesStatus.ready) {
      _notify(FilesNotice.storageNotReady);
      return;
    }
    final String? targetId;
    try {
      targetId = await target();
    } on Object {
      _notify(FilesNotice.actionFailed);
      return;
    }
    var started = 0;
    FilesNotice? problem;
    // Files above Telegram's 2 GB limit go up as numbered parts.
    final uploads = await splitHugeFiles(paths);
    for (final path in uploads) {
      try {
        await services.transfers.enqueueUpload(
          path,
          // Uploads from a collection, tag or search view go to the top level,
          // not to a folder that is not on screen.
          folderId: targetId,
        );
        started++;
      } on TransferRejected catch (e) {
        problem = switch (e.reason) {
          TransferRejection.sourceMissing => FilesNotice.sourceMissing,
          TransferRejection.sourceEmpty => FilesNotice.sourceEmpty,
          TransferRejection.storageNotReady => FilesNotice.storageNotReady,
          TransferRejection.notFound => FilesNotice.notFound,
          TransferRejection.notDownloadable => FilesNotice.actionFailed,
        };
      } on DuplicateTransferException {
        problem = FilesNotice.duplicateTransfer;
      } on Object {
        problem = FilesNotice.actionFailed;
      }
    }
    if (problem != null) {
      _notify(problem);
    } else if (started > 0) {
      _notify(FilesNotice.uploadStarted);
    }
  }

  Future<void> download(FileRecord file) async {
    try {
      final dir = await services.downloadDirectory();
      await services.transfers.enqueueDownload(file.id, directory: dir);
      _notify(FilesNotice.downloadStarted);
    } on TransferRejected catch (e) {
      _notify(
        e.reason == TransferRejection.notDownloadable
            ? FilesNotice.notDownloadable
            : FilesNotice.notFound,
      );
    } on DuplicateTransferException {
      _notify(FilesNotice.duplicateTransfer);
    } on Object {
      _notify(FilesNotice.actionFailed);
    }
  }

  Future<void> cancelTransfer(String id) async {
    try {
      await services.transfers.cancel(id);
    } on Object {
      _notify(FilesNotice.actionFailed);
    }
  }

  Future<void> retryTransfer(String id) async {
    try {
      await services.transfers.retry(id);
    } on DuplicateTransferException {
      _notify(FilesNotice.duplicateTransfer);
    } on Object {
      _notify(FilesNotice.actionFailed);
    }
  }

  /// Queues every failed or interrupted transfer again (not the ones the user
  /// cancelled).
  Future<void> retryFailedTransfers() async {
    final ids = [
      for (final t in transfers)
        if (t.state == TransferState.failed ||
            t.state == TransferState.interrupted)
          t.id,
    ];
    for (final id in ids) {
      try {
        await services.transfers.retry(id);
      } on DuplicateTransferException {
        // Already queued again by another route; nothing to do.
      } on Object {
        _notify(FilesNotice.actionFailed);
      }
    }
  }

  /// Cancels every queued and running transfer.
  Future<void> cancelActiveTransfers() async {
    final ids = [
      for (final t in transfers)
        if (t.state.isActive) t.id,
    ];
    for (final id in ids) {
      try {
        await services.transfers.cancel(id);
      } on Object {
        _notify(FilesNotice.actionFailed);
      }
    }
  }

  Future<void> clearFinishedTransfers() async {
    try {
      await services.transfers.clearFinished();
      transfers = transfers.where((t) => t.state.isActive).toList();
      _notify();
    } on Object {
      _notify(FilesNotice.actionFailed);
    }
  }
}
