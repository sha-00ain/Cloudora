import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../core/format_bytes.dart';
import '../../data/io/file_splitter.dart';
import '../../domain/cache/cache_manager.dart';
import '../../domain/connectivity/connection_monitor.dart';
import '../../domain/index/file_categories.dart';
import '../../domain/index/file_query.dart';
import '../../domain/index/index_models.dart';
import '../../domain/index/integrity.dart';
import '../../domain/index/tags.dart';
import '../../domain/preview/file_preview_service.dart';
import '../../l10n/app_localizations.dart';
import '../common/fast_scrollbar.dart';
import 'collection_labels.dart';
import 'collections_panel.dart';
import 'drive_home.dart';
import 'drive_tools_pages.dart';
import 'file_preview_page.dart';
import 'file_thumb.dart';
import 'folder_rules_page.dart';
import 'import_page.dart';
import 'url_upload.dart';
import 'zip_actions.dart';
import '../../data/io/zip_tool.dart';
import 'integrity_page.dart';
import 'music_controller.dart';
import 'music_page.dart';
import 'share_dialog.dart';
import 'files_controller.dart';
import 'link_share_dialog.dart';
import 'transfers_sheet.dart';
import 'vault_actions.dart';
import '../../data/io/vault_cipher.dart';

/// The Files tab: virtual folders, uploads and downloads.
class FilesPage extends StatefulWidget {
  const FilesPage({required this.controller, this.onBackup, super.key});

  final FilesController controller;

  /// Opens the auto-backup screen (Drive home card); null hides the card.
  final VoidCallback? onBackup;

  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  FilesController get c => widget.controller;
  final _searchField = TextEditingController();
  final _searchFocus = FocusNode();
  var _dragging = false;
  var _panelOpen = false;

  @override
  void initState() {
    super.initState();
    c.addListener(_showNotice);
  }

  @override
  void dispose() {
    c.removeListener(_showNotice);
    _gridScroll.dispose();
    _searchField.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _showNotice() {
    final notice = c.takeNotice();
    if (notice == null || !mounted) return;
    final l = AppLocalizations.of(context);
    final text = switch (notice) {
      FilesNotice.invalidName => l.noticeInvalidName,
      FilesNotice.nameExists => l.noticeNameExists,
      FilesNotice.notFound => l.noticeNotFound,
      FilesNotice.storageNotReady => l.noticeStorageNotReady,
      FilesNotice.duplicateTransfer => l.noticeDuplicate,
      FilesNotice.sourceMissing => l.noticeSourceMissing,
      FilesNotice.sourceEmpty => l.noticeSourceEmpty,
      FilesNotice.notDownloadable => l.noticeNotDownloadable,
      FilesNotice.refreshFailed => l.noticeRefreshFailed,
      FilesNotice.setupFailed => l.noticeSetupFailed,
      FilesNotice.actionFailed => l.noticeActionFailed,
      FilesNotice.uploadStarted => l.noticeUploadStarted,
      FilesNotice.downloadStarted => l.noticeDownloadStarted,
      FilesNotice.refreshed => l.noticeRefreshed(c.lastAdded, c.lastMissing),
      FilesNotice.movedToTrash => l.noticeMovedToTrash,
      FilesNotice.restored => l.noticeRestored,
      FilesNotice.deletedForever => l.noticeDeletedForever,
      FilesNotice.moved => l.noticeMoved,
      FilesNotice.partialFailure => l.noticePartial,
      FilesNotice.previewFailed => l.noticePreviewFailed,
      FilesNotice.cacheCleared => l.noticeCacheCleared,
      FilesNotice.cacheBusy => l.noticeCacheBusy,
      FilesNotice.indexRecovered => l.noticeIndexRecovered,
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<String?> _askName(String title, {String initial = ''}) {
    final l = AppLocalizations.of(context);
    final field = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: field,
          autofocus: true,
          decoration: InputDecoration(labelText: l.itemNameLabel),
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(field.text),
            child: Text(l.saveLabel),
          ),
        ],
      ),
    );
  }

  Future<void> _newFolder() async {
    final name = await _askName(AppLocalizations.of(context).filesNewFolder);
    if (name != null) await c.createFolder(name);
  }

  Future<void> _renameFolder(Folder f) async {
    final name = await _askName(
      AppLocalizations.of(context).renameLabel,
      initial: f.name,
    );
    if (name != null) await c.renameFolder(f.id, name);
  }

  Future<void> _renameFile(FileRecord f) async {
    final name = await _askName(
      AppLocalizations.of(context).renameLabel,
      initial: f.name,
    );
    if (name != null) await c.renameFile(f.id, name);
  }

  Future<void> _removeFolder(Folder f) async {
    final l = AppLocalizations.of(context);
    final mode = await showDialog<FolderRemoval>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.removeFolderTitle),
        content: Text(l.removeFolderBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.cancel),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(FolderRemoval.trashContents),
            child: Text(l.removeFolderTrash),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(FolderRemoval.moveContentsUp),
            child: Text(l.removeFolderKeep),
          ),
        ],
      ),
    );
    if (mode != null) await c.removeFolder(f.id, mode);
  }

  void _showTransfers() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => TransfersSheet(controller: c),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => switch (c.status) {
        FilesStatus.loading => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: Gaps.sm),
              Text(AppLocalizations.of(context).filesLoading),
            ],
          ),
        ),
        FilesStatus.error => _ErrorView(onRetry: c.retryStart),
        FilesStatus.needsSetup => _SetupView(controller: c),
        FilesStatus.ready => _browser(context),
      },
    );
  }

  // ------------------------------------------------------------- dialogs

  Future<void> _addTag(List<String> ids, {bool selection = false}) async {
    final l = AppLocalizations.of(context);
    final name = await _askName(l.addTagLabel);
    if (name == null) return;
    if (selection) {
      await c.addTagToSelected(name);
    } else {
      await c.addTag(ids.single, name);
    }
  }

  Future<void> _tagMenu(Tag t) async {
    final l = AppLocalizations.of(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(l.manageTagLabel),
              onTap: () => Navigator.of(context).pop('rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(l.deleteTagLabel),
              onTap: () => Navigator.of(context).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (choice == 'rename') {
      final name = await _askName(l.manageTagLabel, initial: t.name);
      if (name != null) await c.renameTag(t.id, name);
    } else if (choice == 'delete') {
      await c.deleteTag(t.id);
    }
  }

  Future<void> _moveSelected() async {
    final l = AppLocalizations.of(context);
    final all = await c.allFolders();
    if (!mounted) return;
    final depth = <String, int>{};
    for (final f in all) {
      depth[f.id] = f.parentId == null ? 1 : (depth[f.parentId] ?? 0) + 1;
    }
    final result = await showDialog<_FolderChoice>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l.moveToTitle),
        children: [
          SimpleDialogOption(
            onPressed: () =>
                Navigator.of(context).pop(const _FolderChoice(null)),
            child: Text(l.filesRoot),
          ),
          for (final f in all)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(_FolderChoice(f.id)),
              child: Padding(
                padding: EdgeInsets.only(left: 16.0 * (depth[f.id] ?? 1)),
                child: Text(f.name),
              ),
            ),
        ],
      ),
    );
    if (result != null) await c.moveSelected(result.id);
  }

  Future<bool> _confirmPurge(int count) async {
    final l = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.deleteForeverTitle),
        content: Text(l.deleteForeverBody(count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.deleteForeverLabel),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _purgeSelected() async {
    if (await _confirmPurge(c.selection.length)) await c.purgeSelected();
  }

  Future<void> _emptyTrash() async {
    if (c.files.isEmpty) return;
    if (await _confirmPurge(c.files.length)) await c.emptyTrash();
  }

  Future<void> _purgeOne(FileRecord f) async {
    if (!await _confirmPurge(1)) return;
    c.selection
      ..clear()
      ..add(f.id);
    await c.purgeSelected();
  }

  void _preview(FileRecord f) {
    // Files of the current view that can be previewed: the viewer can step
    // through them with the arrows / Left and Right keys.
    final siblings = [
      for (final x in c.files)
        if (x.state == FileState.present &&
            x.trashedAt == null &&
            FilePreviewService.classify(x) != PreviewKind.unsupported &&
            FilePreviewService.classify(x) != PreviewKind.tooLarge)
          x,
    ];
    final index = siblings.indexWhere((x) => x.id == f.id);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => FilePreviewPage(
          controller: c,
          file: f,
          siblings: index < 0 ? const [] : siblings,
          index: index < 0 ? 0 : index,
        ),
      ),
    );
  }

  // ----------------------------------------------------------------- layout

  String _title(AppLocalizations l) {
    if (c.showingHome) return l.navHome;
    if (c.searchText.trim().isNotEmpty) return l.searchHint;
    if (c.collection != null) return collectionLabel(l, c.collection!);
    if (c.tagId != null) {
      final t = c.tags.where((x) => x.id == c.tagId);
      return t.isEmpty ? l.tagsTitle : t.first.name;
    }
    return c.folderId == null
        ? l.filesRoot
        : '${l.filesRoot} / ${c.trail.map((f) => f.name).join(' / ')}';
  }

  // -------------------------------------------------------- shortcuts

  bool get _typing => _searchFocus.hasFocus;

  Map<ShortcutActivator, VoidCallback> get _bindings => {
    const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
        _searchFocus.requestFocus(),
    const SingleActivator(LogicalKeyboardKey.keyA, control: true): () {
      if (!_typing) c.selectAll();
    },
    const SingleActivator(LogicalKeyboardKey.delete): () {
      if (_typing || !c.selecting || c.inTrash) return;
      c.trashSelected();
    },
    const SingleActivator(LogicalKeyboardKey.delete, shift: true): () {
      if (_typing || !c.selecting || !c.inTrash) return;
      _purgeSelected();
    },
    const SingleActivator(LogicalKeyboardKey.escape): () {
      if (c.selecting) {
        c.clearSelection();
      } else if (_searchField.text.isNotEmpty) {
        _searchField.clear();
        c.search('');
      }
    },
    const SingleActivator(LogicalKeyboardKey.f5): () => c.refresh(),
    const SingleActivator(LogicalKeyboardKey.keyR, control: true): () =>
        c.refresh(),
    const SingleActivator(LogicalKeyboardKey.keyN, control: true): () {
      if (c.inFolderView) _newFolder();
    },
    const SingleActivator(LogicalKeyboardKey.keyU, control: true): () =>
        c.pickAndUpload(),
    const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () {
      if (c.inFolderView && c.folderId != null) c.goUp();
    },
    const SingleActivator(LogicalKeyboardKey.f1): _showShortcuts,
  };

  void _showShortcuts() {
    final l = AppLocalizations.of(context);
    final rows = <(String, String)>[
      ('Ctrl+F', l.shortcutSearch),
      ('Ctrl+A', l.shortcutSelectAll),
      ('Delete', l.shortcutTrash),
      ('Shift+Delete', l.shortcutDeleteForever),
      ('Esc', l.shortcutClear),
      ('F5 / Ctrl+R', l.shortcutRefresh),
      ('Ctrl+N', l.shortcutNewFolder),
      ('Ctrl+U', l.shortcutUpload),
      ('Alt+Up', l.shortcutUp),
      ('F1', l.shortcutHelp),
    ];
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.shortcutsTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 120,
                        child: Text(
                          r.$1,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Expanded(child: Text(r.$2)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.closeLabel),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------ storage and cache

  Future<void> _showCache() => showDialog<void>(
    context: context,
    builder: (context) => _CacheDialog(controller: c),
  );

  Widget _banner(AppLocalizations l) {
    String? text;
    var retry = false;
    if (c.offline) {
      text = l.offlineBanner;
    } else if (c.connection == ConnectionStatus.connecting) {
      text = l.connectingBanner;
    } else if (c.refreshFailed) {
      text = l.refreshFailedBanner;
      retry = true;
    }
    if (text == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Material(
        color: scheme.tertiaryContainer,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Gaps.md,
            vertical: Gaps.xs,
          ),
          child: Row(
            children: [
              Icon(
                c.offline ? Icons.cloud_off_outlined : Icons.sync_problem,
                size: 18,
                color: scheme.onTertiaryContainer,
              ),
              const SizedBox(width: Gaps.sm),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(color: scheme.onTertiaryContainer),
                ),
              ),
              if (retry)
                TextButton(
                  onPressed: c.refreshing ? null : () => c.refresh(),
                  child: Text(l.retryLabel),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _browser(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final main = _main(context, wide);
    final l = AppLocalizations.of(context);
    // The side panel (Home, All files, Starred, ...) lives behind the ☰
    // button: one tap opens it, another closes it. Wide windows push the
    // content aside; phones slide it over the content.
    final panel = CollectionsPanel(controller: c, onTagMenu: _tagMenu);
    Widget body;
    if (wide) {
      body = Row(
        children: [
          if (_panelOpen) ...[panel, const VerticalDivider(width: 1)],
          Expanded(child: main),
        ],
      );
    } else {
      body = Stack(
        fit: StackFit.expand,
        children: [
          main,
          if (_panelOpen) ...[
            GestureDetector(
              key: const Key('collections-scrim'),
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _panelOpen = false),
              child: const ColoredBox(color: Colors.black38),
            ),
            Positioned(
              top: 0,
              bottom: 0,
              left: 0,
              child: Listener(
                // Picking something closes the panel again.
                onPointerUp: (_) =>
                    Future<void>.delayed(const Duration(milliseconds: 120), () {
                      if (mounted) setState(() => _panelOpen = false);
                    }),
                child: Material(
                  elevation: 6,
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  child: panel,
                ),
              ),
            ),
          ],
        ],
      );
    }
    if (Platform.isWindows) {
      body = DropTarget(
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: (detail) {
          setState(() => _dragging = false);
          c.uploadPaths([for (final f in detail.files) f.path]);
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            body,
            if (_dragging)
              IgnorePointer(
                child: ColoredBox(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withValues(alpha: 0.12),
                  child: Center(
                    child: Chip(
                      avatar: const Icon(Icons.upload_file),
                      label: Text(l.dropHere),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return CallbackShortcuts(
      bindings: _bindings,
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: c.inTrash || c.selecting
              ? null
              : FloatingActionButton.extended(
                  onPressed: c.pickAndUpload,
                  icon: const Icon(Icons.upload_file),
                  label: Text(l.filesUpload),
                ),
          body: body,
        ),
      ),
    );
  }

  Widget _main(BuildContext context, bool wide) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final empty = c.folders.isEmpty && c.files.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        c.selecting ? _selectionBar(l) : _header(l, theme),
        _banner(l),
        if (!wide) CollectionsChips(controller: c, onTagMenu: _tagMenu),
        Padding(
          padding: const EdgeInsets.fromLTRB(Gaps.sm, 0, Gaps.sm, Gaps.xs),
          child: TextField(
            key: const Key('files-search'),
            controller: _searchField,
            focusNode: _searchFocus,
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search),
              hintText: l.searchHint,
              border: const OutlineInputBorder(),
            ),
            onChanged: c.search,
          ),
        ),
        if (c.inTrash)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.trashHint, style: theme.textTheme.bodySmall),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: c.files.isEmpty ? null : _emptyTrash,
                    child: Text(l.emptyTrashLabel),
                  ),
                ),
              ],
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: c.showingHome
              ? DriveHome(
                  controller: c,
                  onOpenFile: _open,
                  onBackup: widget.onBackup,
                )
              : empty
              ? _emptyView(l, theme)
              : c.gridView
              ? FastScrollbar(controller: _gridScroll, child: _grid(l))
              : FastScrollbar(
                  controller: _gridScroll,
                  child: ListView(
                    controller: _gridScroll,
                    padding: const EdgeInsets.only(bottom: 88),
                    children: [
                      for (final f in c.folders) _folderTile(l, f),
                      for (final f in c.files) _fileTile(l, f),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _emptyView(AppLocalizations l, ThemeData theme) {
    final folderView = c.inFolderView;
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(Gaps.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.folder_open_outlined,
                    size: 56,
                    color: theme.colorScheme.outline,
                  ),
                  const SizedBox(height: Gaps.sm),
                  Text(
                    folderView ? l.filesEmptyTitle : l.noResultsTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: Gaps.xs),
                  Text(
                    folderView ? l.filesEmptyHint : l.noResultsHint,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(AppLocalizations l, ThemeData theme) {
    final canGoUp = c.inFolderView && c.folderId != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.sm, Gaps.sm, Gaps.xs, Gaps.xs),
      child: Row(
        children: [
          // Phones already have the category chips; the ☰ button is for wide
          // windows, where the full panel opens beside the files.
          if (MediaQuery.sizeOf(context).width >= 840)
            IconButton(
              key: const Key('collections-toggle'),
              tooltip: l.collectionsMenu,
              icon: const Icon(Icons.menu),
              onPressed: () => setState(() => _panelOpen = !_panelOpen),
            ),
          if (canGoUp)
            IconButton(
              tooltip: l.filesUp,
              icon: const Icon(Icons.arrow_upward),
              onPressed: c.goUp,
            ),
          Expanded(
            child: Text(
              _title(l),
              style: theme.textTheme.titleMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          PopupMenuButton<FileSort>(
            key: const Key('sort-menu'),
            tooltip: l.sortTitle,
            icon: const Icon(Icons.sort),
            onSelected: (v) => c.setSort(v),
            itemBuilder: (context) => [
              for (final s in FileSort.values)
                CheckedPopupMenuItem(
                  value: s,
                  checked: c.sort == s,
                  child: Text(sortLabel(l, s)),
                ),
            ],
          ),
          PopupMenuButton<String>(
            key: const Key('filter-menu'),
            tooltip: l.filterTitle,
            icon: Badge(
              isLabelVisible: c.categoryFilter != null || c.starredFilter,
              smallSize: 8,
              child: const Icon(Icons.filter_list),
            ),
            onSelected: (v) {
              if (v == '*star') {
                c.setStarredFilter(!c.starredFilter);
              } else if (v == '*all') {
                c.setCategoryFilter(null);
              } else {
                c.setCategoryFilter(FileCategory.values.byName(v));
              }
            },
            itemBuilder: (context) => [
              CheckedPopupMenuItem(
                value: '*all',
                checked: c.categoryFilter == null,
                child: Text(l.filterAllTypes),
              ),
              for (final cat in FileCategory.values)
                CheckedPopupMenuItem(
                  value: cat.name,
                  checked: c.categoryFilter == cat,
                  child: Text(categoryLabel(l, cat)),
                ),
              const PopupMenuDivider(),
              CheckedPopupMenuItem(
                value: '*star',
                checked: c.starredFilter,
                child: Text(l.filterStarred),
              ),
            ],
          ),
          if (!c.showingHome)
            IconButton(
              key: const Key('select-mode'),
              visualDensity: VisualDensity.compact,
              tooltip: l.selectLabel,
              icon: const Icon(Icons.checklist),
              onPressed: c.startSelecting,
            ),
          IconButton(
            tooltip: l.filesRefresh,
            icon: c.refreshing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync),
            onPressed: c.refreshing ? null : () => c.refresh(),
          ),
          IconButton(
            tooltip: l.transfersTitle,
            icon: Badge(
              isLabelVisible: c.activeTransfers > 0,
              label: Text('${c.activeTransfers}'),
              child: const Icon(Icons.swap_vert),
            ),
            onPressed: _showTransfers,
          ),
          PopupMenuButton<String>(
            key: const Key('more-menu'),
            tooltip: l.moreLabel,
            onSelected: (v) {
              if (v == 'folder') _newFolder();
              if (v == 'view') c.toggleGrid();
              if (v == 'cache') _showCache();
              if (v == 'keys') _showShortcuts();
              if (v == 'storage') {
                _openTool(StorageAnalyticsPage(controller: c));
              }
              if (v == 'duplicates') {
                _openTool(DuplicatesPage(controller: c));
              }
              if (v == 'music') {
                _openMusic();
              }
              if (v == 'imports') {
                _openTool(ImportPage(controller: c));
              }
              if (v == 'integrity') {
                _openTool(IntegrityPage(controller: c));
              }
              if (v == 'vault') {
                _addToVault();
              }
              if (v == 'rules') {
                _openTool(FolderRulesPage(controller: c));
              }
              if (v == 'url') {
                _uploadFromUrl();
              }
              if (v == 'zip') {
                _compressToZip();
              }
              if (v == 'join') {
                _joinParts();
              }
            },
            itemBuilder: (context) => [
              if (c.inFolderView)
                PopupMenuItem(value: 'folder', child: Text(l.filesNewFolder)),
              PopupMenuItem(
                value: 'view',
                child: Text(c.gridView ? l.viewList : l.viewGrid),
              ),
              PopupMenuItem(value: 'storage', child: Text(l.toolsStorageTitle)),
              PopupMenuItem(value: 'duplicates', child: Text(l.toolsDupTitle)),
              PopupMenuItem(value: 'music', child: Text(l.musicTitle)),
              if (c.services.imports != null)
                PopupMenuItem(value: 'imports', child: Text(l.importTitle)),
              PopupMenuItem(value: 'integrity', child: Text(l.integrityTitle)),
              PopupMenuItem(value: 'vault', child: Text(l.vaultAdd)),
              PopupMenuItem(value: 'url', child: Text(l.urlTitle)),
              PopupMenuItem(value: 'zip', child: Text(l.zipCompress)),
              PopupMenuItem(
                key: const Key('menu-join-parts'),
                value: 'join',
                child: Text(l.joinPartsTitle),
              ),
              if (c.services.rules != null)
                PopupMenuItem(value: 'rules', child: Text(l.rulesTitle)),
              PopupMenuItem(value: 'cache', child: Text(l.storageCacheTitle)),
              PopupMenuItem(value: 'keys', child: Text(l.shortcutsTitle)),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openMusic() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final all = await c.allRecords();
    final tracks = [
      for (final f in all)
        if (!f.isTrashed &&
            f.state == FileState.present &&
            categoryOf(f.name, f.mimeType) == FileCategory.audio)
          f,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (!mounted) return;
    if (tracks.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(l.musicNone)));
      return;
    }
    _openTool(
      MusicPage(
        controller: MusicController(tracks: tracks, open: c.openPreview),
      ),
    );
  }

  late final VaultActions _vault = VaultActions(c);
  late final UrlUpload _url = UrlUpload(c);
  late final ZipActions _zip = ZipActions(c);

  /// Joins downloaded `.part001`, `.part002`… files back into the original.
  Future<void> _joinParts() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(content: Text(l.joinPartsPick)));
    final List<String> paths;
    try {
      paths = await c.picker.pickFiles();
    } on Object {
      return;
    }
    if (paths.isEmpty || !mounted) return;
    final plan = planJoin(paths);
    if (plan == null) {
      messenger.showSnackBar(SnackBar(content: Text(l.joinPartsBadNames)));
      return;
    }
    try {
      await joinParts(plan.ordered, plan.output);
      messenger.showSnackBar(SnackBar(content: Text(plan.output)));
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.joinPartsFailed)));
    }
  }

  Future<void> _compressToZip() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final List<String> paths;
    try {
      paths = await c.picker.pickFiles();
    } on Object {
      return;
    }
    if (paths.isEmpty || !mounted) return;
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final name =
        'Cloudora-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}.zip';
    messenger.showSnackBar(SnackBar(content: Text(l.zipCompressing)));
    try {
      final n = await _zip.compressAndUpload(paths, name);
      messenger.showSnackBar(SnackBar(content: Text(l.zipQueued(n))));
    } on ZipException {
      messenger.showSnackBar(SnackBar(content: Text(l.zipTooLarge)));
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.zipFailed)));
    }
  }

  Future<void> _extractSelected() async {
    final files = c.selectedFiles;
    if (files.length != 1) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    c.selection.clear();
    messenger.showSnackBar(SnackBar(content: Text(l.zipExtracting)));
    final r = await _zip.extract(files.single);
    final text = switch (r) {
      ZipExtracted(:final path, :final count) => l.zipExtracted(count, path),
      ZipExtractFailed(failure: ZipFailure.tooLarge) => l.zipTooLarge,
      ZipExtractFailed(failure: ZipFailure.tooManyFiles) => l.zipTooMany,
      ZipExtractFailed(failure: ZipFailure.notZip) => l.zipNotZip,
      ZipExtractFailed(failure: ZipFailure.unsafe) => l.zipUnsafe,
      ZipExtractFailed() => l.zipFailed,
    };
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _uploadFromUrl() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final text = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.urlTitle),
        content: TextField(
          key: const Key('url-field'),
          controller: text,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            hintText: 'https://…',
            helperText: l.urlNote,
            helperMaxLines: 3,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('url-go'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.urlStart),
          ),
        ],
      ),
    );
    if (go != true) return;
    messenger.showSnackBar(SnackBar(content: Text(l.urlDownloading)));
    final r = await _url.start(text.text);
    final msg = switch (r) {
      UrlUploadResult.started => l.urlQueued,
      UrlUploadResult.badUrl => l.urlBad,
      UrlUploadResult.http => l.urlHttp,
      UrlUploadResult.tooLarge => l.urlTooLarge,
      UrlUploadResult.network => l.urlNetwork,
    };
    messenger.showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Asks for a password. [confirm] adds a second field that must match.
  Future<String?> _askPassword({required String title, bool confirm = false}) {
    final l = AppLocalizations.of(context);
    final first = TextEditingController();
    final second = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final mismatch =
              confirm && second.text.isNotEmpty && first.text != second.text;
          final ok =
              first.text.isNotEmpty && (!confirm || first.text == second.text);
          return AlertDialog(
            title: Text(title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (confirm)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(l.vaultWarning),
                  ),
                TextField(
                  key: const Key('vault-password'),
                  controller: first,
                  obscureText: true,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: l.vaultPassword),
                ),
                if (confirm)
                  TextField(
                    key: const Key('vault-password-confirm'),
                    controller: second,
                    obscureText: true,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: l.vaultPasswordAgain,
                      errorText: mismatch ? l.vaultMismatch : null,
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l.cancel),
              ),
              FilledButton(
                key: const Key('vault-confirm'),
                onPressed: ok ? () => Navigator.pop(ctx, first.text) : null,
                child: Text(l.vaultContinue),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _addToVault() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final List<String> paths;
    try {
      paths = await c.picker.pickFiles();
    } on Object {
      return;
    }
    if (paths.isEmpty || !mounted) return;
    final password = await _askPassword(title: l.vaultAdd, confirm: true);
    if (password == null) return;
    messenger.showSnackBar(SnackBar(content: Text(l.vaultEncrypting)));
    try {
      final n = await _vault.encryptAndUpload(paths, password);
      messenger.showSnackBar(SnackBar(content: Text(l.vaultQueued(n))));
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.vaultFailed)));
    }
  }

  Future<void> _decryptSelected() async {
    final files = c.selectedFiles;
    if (files.length != 1) return;
    final file = files.single;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final password = await _askPassword(title: l.vaultDecrypt);
    if (password == null) return;
    c.selection.clear();
    messenger.showSnackBar(SnackBar(content: Text(l.vaultDecrypting)));
    final result = await _vault.decrypt(file, password);
    final text = switch (result) {
      VaultDecrypted(:final path) => l.vaultSaved(path),
      VaultDecryptFailed(failure: VaultFailure.wrongPasswordOrDamaged) =>
        l.vaultWrongPassword,
      VaultDecryptFailed(failure: VaultFailure.notVault) => l.vaultNotVault,
      VaultDecryptFailed(failure: VaultFailure.unsupportedVersion) =>
        l.vaultNewerVersion,
      VaultDecryptFailed(failure: VaultFailure.truncated) => l.vaultTruncated,
      VaultDecryptFailed() => l.vaultFailed,
    };
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _editNote() async {
    final notes = c.services.notes;
    final files = c.selectedFiles;
    if (notes == null || files.length != 1) return;
    final file = files.single;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final text = TextEditingController(text: await notes.read(file.id));
    if (!mounted) return;
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.noteTitle(file.name)),
        content: TextField(
          key: const Key('note-field'),
          controller: text,
          autofocus: true,
          maxLines: 6,
          maxLength: FileNotes.maxLength,
          decoration: InputDecoration(hintText: l.noteHint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('note-save'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.noteSave),
          ),
        ],
      ),
    );
    final value = text.text;
    text.dispose();
    if (save != true) return;
    final stored = await notes.write(file.id, value);
    messenger.showSnackBar(
      SnackBar(content: Text(stored.isEmpty ? l.noteRemoved : l.noteSaved)),
    );
  }

  void _openTool(Widget page) {
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));
  }

  Widget _selectionBar(AppLocalizations l) {
    final inTrash = c.inTrash;
    final missing = c.collection == SmartCollection.missing;
    final allStarred =
        c.selectedFiles.isNotEmpty && c.selectedFiles.every((f) => f.starred);
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gaps.xs),
        child: Row(
          children: [
            IconButton(
              tooltip: l.clearSelectionLabel,
              icon: const Icon(Icons.close),
              onPressed: c.clearSelection,
            ),
            Expanded(child: Text(l.selectedCount(c.selection.length))),
            if (c.selection.length < c.files.length)
              IconButton(
                key: const Key('selection-all'),
                tooltip: l.selectAllLabel,
                icon: const Icon(Icons.select_all),
                onPressed: c.selectAll,
              ),
            if (c.selection.isNotEmpty)
              IconButton(
                key: const Key('selection-none'),
                tooltip: l.unselectAllLabel,
                icon: const Icon(Icons.deselect),
                onPressed: c.clearSelection,
              ),
            if (!inTrash)
              IconButton(
                tooltip: allStarred ? l.unstarLabel : l.starLabel,
                icon: Icon(allStarred ? Icons.star : Icons.star_outline),
                onPressed: () => c.setStarredSelected(!allStarred),
              ),
            if (inTrash) ...[
              IconButton(
                tooltip: l.restoreLabel,
                icon: const Icon(Icons.restore_from_trash_outlined),
                onPressed: c.restoreSelected,
              ),
              IconButton(
                tooltip: l.deleteForeverLabel,
                icon: const Icon(Icons.delete_forever_outlined),
                onPressed: _purgeSelected,
              ),
            ] else
              IconButton(
                tooltip: l.trashLabel,
                icon: const Icon(Icons.delete_outline),
                onPressed: c.trashSelected,
              ),
            PopupMenuButton<String>(
              key: const Key('selection-menu'),
              onSelected: (v) {
                switch (v) {
                  case 'all':
                    c.selectAll();
                  case 'tag':
                    _addTag(const [], selection: true);
                  case 'move':
                    _moveSelected();
                  case 'note':
                    _editNote();
                  case 'rename':
                    _openTool(
                      BulkRenamePage(controller: c, files: c.selectedFiles),
                    );
                  case 'download':
                    c.downloadSelected();
                  case 'decrypt':
                    _decryptSelected();
                  case 'extract':
                    _extractSelected();
                  case 'share':
                    shareFlow(context, c, fileIds: c.selection.toList());
                  case 'forget':
                    c.forgetSelectedMissing();
                  case 'hide':
                    AppScope.of(
                      context,
                    ).settings.vaultHideDrive(c.selection.toList());
                    c.clearSelection();
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(value: 'all', child: Text(l.selectAllLabel)),
                if (!inTrash)
                  PopupMenuItem(
                    key: const Key('selection-hide'),
                    value: 'hide',
                    child: Text(l.vaultHideTooltip),
                  ),
                if (!inTrash) ...[
                  PopupMenuItem(value: 'tag', child: Text(l.addTagLabel)),
                  PopupMenuItem(value: 'move', child: Text(l.moveLabel)),
                  PopupMenuItem(
                    value: 'rename',
                    child: Text(l.toolsRenameTitle),
                  ),
                  if (c.selectedFiles.length == 1 && c.services.notes != null)
                    PopupMenuItem(value: 'note', child: Text(l.noteMenu)),
                  PopupMenuItem(
                    value: 'download',
                    child: Text(l.downloadLabel),
                  ),
                  if (c.selectedFiles.length == 1 &&
                      ZipActions.isZipName(c.selectedFiles.single.name))
                    PopupMenuItem(value: 'extract', child: Text(l.zipExtract)),
                  if (c.selectedFiles.length == 1 &&
                      VaultCipher.isVaultName(c.selectedFiles.single.name))
                    PopupMenuItem(
                      value: 'decrypt',
                      child: Text(l.vaultDecrypt),
                    ),
                  if (c.canShare)
                    PopupMenuItem(value: 'share', child: Text(l.shareLabel)),
                ],
                if (missing)
                  PopupMenuItem(value: 'forget', child: Text(l.forgetLabel)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _grid(AppLocalizations l) {
    return GridView.extent(
      controller: _gridScroll,
      maxCrossAxisExtent: 180,
      padding: const EdgeInsets.fromLTRB(Gaps.sm, Gaps.sm, Gaps.sm, 88),
      mainAxisSpacing: Gaps.sm,
      crossAxisSpacing: Gaps.sm,
      children: [
        for (final f in c.folders)
          Card(
            child: Stack(
              children: [
                InkWell(
                  onTap: () => c.openFolder(f.id),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.folder_outlined, size: 40),
                      const SizedBox(height: Gaps.xs),
                      Text(
                        f.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (!c.selecting)
                  Positioned(top: 0, right: 0, child: _folderMenu(l, f)),
              ],
            ),
          ),
        for (final f in c.files)
          GestureDetector(
            key: _tileKey(f.id),
            behavior: HitTestBehavior.deferToChild,
            // Press and hold, then drag across tiles to select a run of
            // files (like Google Photos).
            onLongPressStart: (d) {
              _dragLast = f.id;
              if (!c.selection.contains(f.id)) c.toggleSelected(f.id);
            },
            onLongPressMoveUpdate: (d) => _dragSelectAt(d.globalPosition),
            onLongPressEnd: (_) => _dragLast = null,
            child: Card(
              color: c.selection.contains(f.id)
                  ? Theme.of(context).colorScheme.secondaryContainer
                  : null,
              child: Stack(
                children: [
                  InkWell(
                    onTap: () => _open(f),
                    child: Padding(
                      padding: const EdgeInsets.all(Gaps.sm),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(
                          width: 150,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              FileThumb(
                                service: c.services.thumbnails,
                                file: f,
                                size: 64,
                                fallback: Icon(_iconFor(f), size: 40),
                              ),
                              const SizedBox(height: Gaps.xs),
                              Text(
                                f.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                              ),
                              Text(
                                f.state == FileState.missing
                                    ? l.fileMissingBadge
                                    : formatBytes(f.size),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              if (f.starred) const Icon(Icons.star, size: 16),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (!c.selecting)
                    Positioned(top: 0, right: 0, child: _fileMenu(l, f)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  final _tileKeys = <String, GlobalKey>{};
  final _gridScroll = ScrollController();
  String? _dragLast;

  GlobalKey _tileKey(String id) => _tileKeys.putIfAbsent(id, GlobalKey.new);

  /// Selects the tile under [global] while a press-and-drag is going on, and
  /// scrolls the grid when the finger nears the top or bottom edge.
  void _dragSelectAt(Offset global) {
    for (final e in _tileKeys.entries) {
      final box = e.value.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached) continue;
      if (box.size.contains(box.globalToLocal(global)) && e.key != _dragLast) {
        _dragLast = e.key;
        if (!c.selection.contains(e.key)) c.toggleSelected(e.key);
        break;
      }
    }
    if (!_gridScroll.hasClients) return;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight + 40;
    final bottom = MediaQuery.sizeOf(context).height - 140;
    final pos = _gridScroll.position;
    if (global.dy < top) {
      _gridScroll.jumpTo((pos.pixels - 14).clamp(0, pos.maxScrollExtent));
    } else if (global.dy > bottom) {
      _gridScroll.jumpTo((pos.pixels + 14).clamp(0, pos.maxScrollExtent));
    }
  }

  Widget _folderMenu(AppLocalizations l, Folder f) => PopupMenuButton<String>(
    key: Key('folder-menu-${f.id}'),
    onSelected: (v) {
      if (v == 'rename') _renameFolder(f);
      if (v == 'remove') _removeFolder(f);
      if (v == 'share') shareFlow(context, c, folderIds: [f.id]);
    },
    itemBuilder: (context) => [
      if (c.canShare) PopupMenuItem(value: 'share', child: Text(l.shareLabel)),
      PopupMenuItem(value: 'rename', child: Text(l.renameLabel)),
      PopupMenuItem(value: 'remove', child: Text(l.removeLabel)),
    ],
  );

  /// The ⋮ menu of a file in the grid (same actions as in the list).
  Widget _fileMenu(AppLocalizations l, FileRecord f) {
    final trashed = f.trashedAt != null;
    final missing = f.state == FileState.missing;
    return PopupMenuButton<String>(
      key: Key('file-menu-${f.id}'),
      onSelected: (v) {
        switch (v) {
          case 'download':
            c.download(f);
          case 'share':
            shareFlow(context, c, fileIds: [f.id]);
          case 'link':
            showLinkShare(
              context,
              name: f.name,
              size: f.size,
              open: () => c.shareStream(f),
            );
          case 'rename':
            _renameFile(f);
          case 'tag':
            _addTag([f.id]);
          case 'select':
            c.toggleSelected(f.id);
          case 'trash':
            c.trashFile(f.id);
          case 'restore':
            c.restoreFile(f.id);
          case 'purge':
            _purgeOne(f);
        }
      },
      itemBuilder: (context) => trashed
          ? [
              PopupMenuItem(value: 'restore', child: Text(l.restoreLabel)),
              PopupMenuItem(value: 'purge', child: Text(l.deleteForeverLabel)),
            ]
          : [
              if (!missing)
                PopupMenuItem(value: 'download', child: Text(l.downloadLabel)),
              if (!missing && c.canShare)
                PopupMenuItem(value: 'share', child: Text(l.shareLabel)),
              if (!missing)
                PopupMenuItem(value: 'link', child: Text(l.linkMenu)),
              PopupMenuItem(value: 'rename', child: Text(l.renameLabel)),
              PopupMenuItem(value: 'tag', child: Text(l.addTagLabel)),
              PopupMenuItem(value: 'select', child: Text(l.selectLabel)),
              PopupMenuItem(value: 'trash', child: Text(l.trashLabel)),
            ],
    );
  }

  IconData _iconFor(FileRecord f) {
    if (f.state == FileState.missing) return Icons.cloud_off_outlined;
    return switch (categoryOf(f.name, f.mimeType)) {
      FileCategory.image => Icons.image_outlined,
      FileCategory.video => Icons.movie_outlined,
      FileCategory.audio => Icons.audiotrack_outlined,
      FileCategory.document => Icons.description_outlined,
      FileCategory.archive => Icons.archive_outlined,
      FileCategory.other => Icons.insert_drive_file_outlined,
    };
  }

  void _open(FileRecord f) {
    if (c.selecting) {
      c.toggleSelected(f.id);
    } else if (f.state == FileState.missing || f.trashedAt != null) {
      return;
    } else {
      _preview(f);
    }
  }

  Widget _folderTile(AppLocalizations l, Folder f) {
    return ListTile(
      leading: const Icon(Icons.folder_outlined),
      title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () => c.openFolder(f.id),
      trailing: PopupMenuButton<String>(
        onSelected: (v) {
          if (v == 'rename') _renameFolder(f);
          if (v == 'remove') _removeFolder(f);
          if (v == 'share') shareFlow(context, c, folderIds: [f.id]);
        },
        itemBuilder: (context) => [
          if (c.canShare)
            PopupMenuItem(value: 'share', child: Text(l.shareLabel)),
          PopupMenuItem(value: 'rename', child: Text(l.renameLabel)),
          PopupMenuItem(value: 'remove', child: Text(l.removeLabel)),
        ],
      ),
    );
  }

  Widget _fileTile(AppLocalizations l, FileRecord f) {
    final missing = f.state == FileState.missing;
    final trashed = f.trashedAt != null;
    final selected = c.selection.contains(f.id);
    final tagNames = (c.fileTags[f.id] ?? const <Tag>[])
        .map((t) => '#${t.name}')
        .join(' ');
    final base = missing ? l.fileMissingBadge : formatBytes(f.size);
    return ListTile(
      selected: selected,
      leading: c.selecting
          ? Icon(selected ? Icons.check_circle : Icons.circle_outlined)
          : FileThumb(
              service: c.services.thumbnails,
              file: f,
              size: 40,
              fallback: Icon(_iconFor(f)),
            ),
      title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        tagNames.isEmpty ? base : '$base  $tagNames',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _open(f),
      onLongPress: () => c.toggleSelected(f.id),
      trailing: c.selecting
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!trashed)
                  IconButton(
                    tooltip: f.starred ? l.unstarLabel : l.starLabel,
                    icon: Icon(f.starred ? Icons.star : Icons.star_outline),
                    onPressed: () => c.toggleStar(f),
                  ),
                PopupMenuButton<String>(
                  onSelected: (v) {
                    switch (v) {
                      case 'download':
                        c.download(f);
                      case 'share':
                        shareFlow(context, c, fileIds: [f.id]);
                      case 'link':
                        showLinkShare(
                          context,
                          name: f.name,
                          size: f.size,
                          open: () => c.shareStream(f),
                        );
                      case 'rename':
                        _renameFile(f);
                      case 'tag':
                        _addTag([f.id]);
                      case 'trash':
                        c.trashFile(f.id);
                      case 'restore':
                        c.restoreFile(f.id);
                      case 'purge':
                        _purgeOne(f);
                    }
                  },
                  itemBuilder: (context) => trashed
                      ? [
                          PopupMenuItem(
                            value: 'restore',
                            child: Text(l.restoreLabel),
                          ),
                          PopupMenuItem(
                            value: 'purge',
                            child: Text(l.deleteForeverLabel),
                          ),
                        ]
                      : [
                          if (!missing)
                            PopupMenuItem(
                              value: 'download',
                              child: Text(l.downloadLabel),
                            ),
                          if (!missing && c.canShare)
                            PopupMenuItem(
                              value: 'share',
                              child: Text(l.shareLabel),
                            ),
                          if (!missing)
                            PopupMenuItem(
                              value: 'link',
                              child: Text(l.linkMenu),
                            ),
                          PopupMenuItem(
                            value: 'rename',
                            child: Text(l.renameLabel),
                          ),
                          PopupMenuItem(
                            value: 'tag',
                            child: Text(l.addTagLabel),
                          ),
                          PopupMenuItem(
                            value: 'trash',
                            child: Text(l.trashLabel),
                          ),
                        ],
                ),
              ],
            ),
    );
  }
}

class _FolderChoice {
  const _FolderChoice(this.id);
  final String? id;
}

class _SetupView extends StatelessWidget {
  const _SetupView({required this.controller});

  final FilesController controller;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = controller;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Gaps.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                Icons.cloud_outlined,
                size: 56,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: Gaps.md),
              Text(
                l.filesSetupTitle,
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Gaps.sm),
              Text(l.filesSetupBody, textAlign: TextAlign.center),
              const SizedBox(height: Gaps.lg),
              FilledButton(
                onPressed: c.busy ? null : c.setupChannel,
                child: c.busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l.filesSetupCreate),
              ),
              const SizedBox(height: Gaps.sm),
              OutlinedButton(
                onPressed: c.busy ? null : c.findExistingChannels,
                child: Text(l.filesSetupFind),
              ),
              if (c.candidatesSearched) ...[
                const SizedBox(height: Gaps.md),
                if (c.candidates.isEmpty)
                  Text(l.filesSetupNone, textAlign: TextAlign.center)
                else
                  for (final cand in c.candidates)
                    ListTile(
                      leading: const Icon(Icons.campaign_outlined),
                      title: Text(cand.title),
                      trailing: TextButton(
                        onPressed: c.busy
                            ? null
                            : () => c.adoptChannel(cand.chatId),
                        child: Text(l.filesSetupUse),
                      ),
                    ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Gaps.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 56,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: Gaps.sm),
              Text(
                l.filesErrorTitle,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Gaps.xs),
              Text(l.filesErrorBody, textAlign: TextAlign.center),
              const SizedBox(height: Gaps.md),
              FilledButton(onPressed: onRetry, child: Text(l.retryLabel)),
            ],
          ),
        ),
      ),
    );
  }
}

class _CacheDialog extends StatefulWidget {
  const _CacheDialog({required this.controller});
  final FilesController controller;

  @override
  State<_CacheDialog> createState() => _CacheDialogState();
}

class _CacheDialogState extends State<_CacheDialog> {
  CacheStats? _stats;
  var _loaded = false;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await widget.controller.cacheStats();
    if (!mounted) return;
    setState(() {
      _stats = s;
      _loaded = true;
    });
  }

  Future<void> _clear() async {
    setState(() => _busy = true);
    await widget.controller.clearCache();
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final s = _stats;
    return AlertDialog(
      title: Text(l.storageCacheTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_loaded)
            const LinearProgressIndicator()
          else
            Text(
              s == null
                  ? l.cacheUnavailable
                  : l.cacheSize(formatBytes(s.bytes), s.fileCount),
            ),
          const SizedBox(height: Gaps.sm),
          Text(l.cacheHint, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.closeLabel),
        ),
        FilledButton(
          onPressed: _busy || !_loaded || s == null ? null : _clear,
          child: Text(l.cacheClear),
        ),
      ],
    );
  }
}
