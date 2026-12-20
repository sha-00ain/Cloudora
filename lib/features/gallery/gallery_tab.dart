import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../app/theme/platform_metrics.dart';
import '../../domain/gallery/gallery_models.dart';
import '../../domain/index/file_categories.dart';
import '../../domain/index/file_query.dart';
import '../../domain/index/index_models.dart';
import '../../l10n/app_localizations.dart';
import '../backup/backup_runner.dart';
import '../common/fast_scrollbar.dart';
import '../files/file_preview_page.dart';
import '../files/drive_home.dart' show iconForRecord;
import '../files/file_thumb.dart';
import '../files/files_controller.dart';
import '../settings/settings_controller.dart';
import 'gallery_controller.dart';
import 'gallery_viewer.dart';

/// Photos and videos of this device, with their cloud status: a Google
/// Photos-style timeline that uses the user's Telegram cloud.
class GalleryTab extends StatelessWidget {
  const GalleryTab({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scope = AppScope.of(context);
    final hub = scope.backupHub;
    if (hub == null ||
        scope.mediaScanner == null ||
        scope.galleryPrefs == null) {
      return Center(child: Text(l.galleryNotAvailable));
    }
    return ListenableBuilder(
      listenable: Listenable.merge([hub, hub.drive]),
      builder: (context, _) {
        final runner = hub.value;
        final drive = hub.drive.value;
        if (runner == null || drive == null) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: Gaps.md),
                Text(l.galleryLoading),
              ],
            ),
          );
        }
        return _GalleryBody(
          key: ObjectKey(runner),
          runner: runner,
          drive: drive,
        );
      },
    );
  }
}

class _GalleryBody extends StatefulWidget {
  const _GalleryBody({required this.runner, required this.drive, super.key});

  final BackupRunner runner;
  final FilesController drive;

  @override
  State<_GalleryBody> createState() => _GalleryBodyState();
}

class _GalleryBodyState extends State<_GalleryBody> {
  GalleryController? _c;
  SettingsController? _settings;
  final _scroll = ScrollController();
  final _tileKeys = <String, GlobalKey>{};
  String? _dragLast;

  void _onSettings() => _c?.setHidden(_settings!.vaultGallery);

  GlobalKey _tileKey(String id) => _tileKeys.putIfAbsent(id, GlobalKey.new);

  /// Press-and-hold, then drag over other tiles to select them (Google
  /// Photos style); the grid scrolls when the finger nears an edge.
  void _dragSelectAt(Offset global) {
    final c = _c;
    if (c == null) return;
    for (final e in _tileKeys.entries) {
      final box = e.value.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached) continue;
      if (box.size.contains(box.globalToLocal(global)) && e.key != _dragLast) {
        _dragLast = e.key;
        if (!c.selectedKeys.contains(e.key)) {
          final m = c.items.where((x) => x.backupKey == e.key);
          if (m.isNotEmpty) c.toggleSelected(m.first);
        }
        break;
      }
    }
    if (!_scroll.hasClients) return;
    final top = MediaQuery.paddingOf(context).top + 120;
    final bottom = MediaQuery.sizeOf(context).height - 140;
    final pos = _scroll.position;
    if (global.dy < top) {
      _scroll.jumpTo((pos.pixels - 14).clamp(0, pos.maxScrollExtent));
    } else if (global.dy > bottom) {
      _scroll.jumpTo((pos.pixels + 14).clamp(0, pos.maxScrollExtent));
    }
  }

  var _albums = false;
  var _searching = false;
  final _search = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c != null) return;
    final scope = AppScope.of(context);
    final c = GalleryController(
      scanner: scope.mediaScanner!,
      store: widget.runner.store,
      service: widget.runner.service,
      prefs: scope.galleryPrefs!,
      loadCloud: _loadCloud,
    );
    _c = c;
    c.setHidden(scope.settings.vaultGallery);
    scope.settings.addListener(_onSettings);
    _settings = scope.settings;
    c.refresh();
    // Backups finish later: refresh the ticks when a scan completes.
    widget.runner.addListener(_onRunner);
  }

  var _wasRunning = false;
  void _onRunner() {
    final running = widget.runner.running;
    if (_wasRunning && !running) _c?.refresh();
    _wasRunning = running;
  }

  Future<List<FileRecord>> _loadCloud() async {
    final files = widget.drive.services.files;
    final images = await files.query(
      const FileQuery(
        anyFolder: true,
        category: FileCategory.image,
        limit: 5000,
      ),
    );
    final videos = await files.query(
      const FileQuery(
        anyFolder: true,
        category: FileCategory.video,
        limit: 5000,
      ),
    );
    return [...images, ...videos];
  }

  @override
  void dispose() {
    widget.runner.removeListener(_onRunner);
    _settings?.removeListener(_onSettings);
    _scroll.dispose();
    _c?.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _toggleAutoBackup(bool on) async {
    final runner = widget.runner;
    final scope = AppScope.of(context);
    if (on && runner.config.folders.isEmpty) {
      final roots = runner.presets.isNotEmpty
          ? [for (final p in runner.presets) p.path]
          : [
              for (final r in scope.mediaScanner!.roots)
                if (Directory(r).existsSync()) r,
            ];
      for (final r in roots) {
        await runner.addFolder(r);
      }
    }
    await runner.setEnabled(on);
    await _c?.refresh();
  }

  Future<void> _backUp(Future<int> Function() action) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final n = await action();
    messenger.showSnackBar(SnackBar(content: Text(l.galleryQueued(n))));
  }

  void _openViewer(List<DeviceMedia> list, int index) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GalleryViewer(
          controller: _c!,
          items: list,
          initialIndex: index,
          onBackUp: (m) => _backUp(() => _c!.backUp(only: [m])),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _c!;
    return ListenableBuilder(
      listenable: Listenable.merge([c, widget.runner]),
      builder: (context, _) {
        final l = AppLocalizations.of(context);
        return Column(
          children: [
            _header(context, c, l),
            Expanded(
              child: c.loading && c.items.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: c.refresh,
                      child: _albums
                          ? _albumList(context, c, l)
                          : FastScrollbar(
                              controller: _scroll,
                              labelAt: (f) => _dateLabel(c, f),
                              child: _timeline(context, c, l),
                            ),
                    ),
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------- header

  Widget _header(
    BuildContext context,
    GalleryController c,
    AppLocalizations l,
  ) {
    final theme = Theme.of(context);
    if (c.selecting) {
      return Material(
        color: theme.colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Gaps.sm,
            vertical: Gaps.xs,
          ),
          child: Row(
            children: [
              IconButton(
                key: const Key('gallery-clear-selection'),
                icon: const Icon(Icons.close),
                onPressed: c.clearSelection,
              ),
              Expanded(
                child: Text(
                  l.gallerySelected(c.selectedKeys.length),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                key: const Key('gallery-hide-selected'),
                tooltip: l.vaultHideTooltip,
                icon: const Icon(Icons.lock_outline),
                onPressed: () {
                  _settings?.vaultHideGallery(c.selectedKeys);
                  c.clearSelection();
                },
              ),
              TextButton(
                onPressed: c.selectAllVisible,
                child: Text(l.gallerySelectAll),
              ),
              FilledButton.icon(
                key: const Key('gallery-backup-selected'),
                icon: const Icon(Icons.cloud_upload_outlined),
                label: Text(l.galleryBackUpSelected),
                onPressed: () => _backUp(c.backUp),
              ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.sm, 0),
      child: Row(
        children: [
          Expanded(
            child: _searching
                ? TextField(
                    key: const Key('gallery-search'),
                    controller: _search,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: l.gallerySearch,
                      prefixIcon: const Icon(Icons.search),
                      isDense: true,
                    ),
                    onChanged: c.setQuery,
                  )
                : Text(l.galleryTitle, style: theme.textTheme.headlineSmall),
          ),
          IconButton(
            key: const Key('gallery-search-toggle'),
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () {
              setState(() => _searching = !_searching);
              if (!_searching) {
                _search.clear();
                c.setQuery('');
              }
            },
          ),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: false, label: Text(l.galleryTimeline)),
              ButtonSegment(value: true, label: Text(l.galleryAlbums)),
            ],
            selected: {_albums},
            onSelectionChanged: (s) => setState(() => _albums = s.first),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------- timeline

  Widget _backupCard(
    BuildContext context,
    GalleryController c,
    AppLocalizations l,
  ) {
    final theme = Theme.of(context);
    final on = widget.runner.config.enabled;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Gaps.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              key: const Key('gallery-auto-backup'),
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.backup_outlined),
              title: Text(l.galleryAutoBackup),
              subtitle: Text(
                on ? l.galleryAutoBackupOn : l.galleryAutoBackupOff,
              ),
              value: on,
              onChanged: _toggleAutoBackup,
            ),
            if (c.notBackedUpCount > 0)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l.galleryNotBackedUp(c.notBackedUpCount),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    key: const Key('gallery-backup-all'),
                    onPressed: () => _backUp(c.backUpAllNew),
                    child: Text(l.galleryBackUpNow),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _filters(GalleryController c, AppLocalizations l) {
    final labels = {
      GalleryFilter.all: l.galleryFilterAll,
      GalleryFilter.photos: l.galleryFilterPhotos,
      GalleryFilter.videos: l.galleryFilterVideos,
      GalleryFilter.favorites: l.galleryFilterFavorites,
      GalleryFilter.notBackedUp: l.galleryFilterNotBackedUp,
    };
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final e in labels.entries)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: Gaps.sm),
              child: ChoiceChip(
                key: Key('gallery-filter-${e.key.name}'),
                label: Text(e.value),
                selected: c.filter == e.key,
                onSelected: (_) => c.setFilter(e.key),
              ),
            ),
        ],
      ),
    );
  }

  String? _dateLabel(GalleryController c, double fraction) {
    final sections = c.sections;
    if (sections.isEmpty) return null;
    final total = sections.fold<int>(0, (n, s) => n + s.items.length);
    var target = (fraction * total).floor();
    for (final s in sections) {
      if (target < s.items.length) {
        return DateFormat.yMMMd(
          Localizations.localeOf(context).toString(),
        ).format(s.day);
      }
      target -= s.items.length;
    }
    return DateFormat.yMMMd(
      Localizations.localeOf(context).toString(),
    ).format(sections.last.day);
  }

  Widget _timeline(
    BuildContext context,
    GalleryController c,
    AppLocalizations l,
  ) {
    final theme = Theme.of(context);
    final tile = PlatformMetrics.of(context).isDesktop ? 140.0 : 112.0;
    final visible = c.visible;
    final sections = c.sections;
    final memories = c.filter == GalleryFilter.all && c.query.isEmpty
        ? c.memories
        : const <DeviceMedia>[];
    final cloudOnly = c.cloudOnly;

    return CustomScrollView(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Gaps.md),
          sliver: SliverList.list(
            children: [
              _backupCard(context, c, l),
              _filters(c, l),
              if (memories.isNotEmpty) ...[
                const SizedBox(height: Gaps.sm),
                Text(l.galleryOnThisDay, style: theme.textTheme.titleMedium),
                const SizedBox(height: Gaps.xs),
                SizedBox(
                  key: const Key('gallery-memories'),
                  height: 120,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: memories.length,
                    separatorBuilder: (_, _) => const SizedBox(width: Gaps.xs),
                    itemBuilder: (context, i) => SizedBox(
                      width: 120,
                      child: _MediaTile(
                        media: memories[i],
                        controller: c,
                        onTap: () => _openViewer(memories, i),
                        onLongPress: () => c.toggleSelected(memories[i]),
                      ),
                    ),
                  ),
                ),
              ],
              if (visible.isEmpty && cloudOnly.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Gaps.xl),
                  child: Column(
                    children: [
                      Icon(
                        Icons.photo_library_outlined,
                        size: 56,
                        color: theme.colorScheme.outline,
                      ),
                      const SizedBox(height: Gaps.sm),
                      Text(
                        c.items.isEmpty ? l.galleryEmpty : l.galleryNoMatches,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (c.items.isEmpty) ...[
                        const SizedBox(height: Gaps.xs),
                        Text(l.galleryEmptyHint, textAlign: TextAlign.center),
                        const SizedBox(height: Gaps.sm),
                        OutlinedButton(
                          key: const Key('gallery-allow-access'),
                          onPressed: () async {
                            await AppScope.of(
                              context,
                            ).backupPlatform?.requestMediaAccess();
                            await c.refresh();
                          },
                          child: Text(l.galleryAllowAccess),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
        for (final s in sections) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              Gaps.md,
              Gaps.md,
              Gaps.md,
              Gaps.xs,
            ),
            sliver: SliverToBoxAdapter(
              child: Text(
                MaterialLocalizations.of(context).formatFullDate(s.day),
                style: theme.textTheme.titleSmall,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.md),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: tile,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
              ),
              itemCount: s.items.length,
              itemBuilder: (context, i) => _MediaTile(
                media: s.items[i],
                controller: c,
                onTap: () => c.selecting
                    ? c.toggleSelected(s.items[i])
                    : _openViewer(visible, visible.indexOf(s.items[i])),
                dragKey: _tileKey(s.items[i].backupKey),
                onDragStart: () {
                  _dragLast = s.items[i].backupKey;
                  if (!c.isSelected(s.items[i])) c.toggleSelected(s.items[i]);
                },
                onDragMove: _dragSelectAt,
                onDragEnd: () => _dragLast = null,
              ),
            ),
          ),
        ],
        if (cloudOnly.isNotEmpty) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              Gaps.md,
              Gaps.lg,
              Gaps.md,
              Gaps.xs,
            ),
            sliver: SliverToBoxAdapter(
              child: Text(
                l.galleryOnlyCloud,
                style: theme.textTheme.titleSmall,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.md),
            sliver: SliverGrid.builder(
              key: const Key('gallery-cloud-only'),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: tile,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
              ),
              itemCount: cloudOnly.length,
              itemBuilder: (context, i) => InkWell(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FilePreviewPage(
                      controller: widget.drive,
                      file: cloudOnly[i],
                      siblings: cloudOnly,
                      index: i,
                    ),
                  ),
                ),
                child: FileThumb(
                  service: widget.drive.services.thumbnails,
                  file: cloudOnly[i],
                  size: tile,
                  fallback: Icon(iconForRecord(cloudOnly[i])),
                ),
              ),
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: Gaps.xl)),
      ],
    );
  }

  // --------------------------------------------------------------- albums

  Widget _albumList(
    BuildContext context,
    GalleryController c,
    AppLocalizations l,
  ) {
    final albums = GalleryLogic.albumsOf(c.visible);
    final theme = Theme.of(context);
    if (albums.isEmpty) {
      return ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(Gaps.xl),
            child: Center(child: Text(l.galleryNoMatches)),
          ),
        ],
      );
    }
    return GridView.builder(
      key: const Key('gallery-albums'),
      padding: const EdgeInsets.all(Gaps.md),
      physics: const AlwaysScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisSpacing: Gaps.sm,
        crossAxisSpacing: Gaps.sm,
        childAspectRatio: 0.9,
      ),
      itemCount: albums.length,
      itemBuilder: (context, i) {
        final a = albums[i];
        return InkWell(
          borderRadius: BorderRadius.circular(Radii.card),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  _AlbumPage(album: a, controller: c, onOpen: _openViewer),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.card),
                  child: SizedBox.expand(
                    child: _MediaImage(media: a.cover, size: 256),
                  ),
                ),
              ),
              const SizedBox(height: Gaps.xs),
              Text(
                a.name.isEmpty ? '—' : a.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
              Text(
                l.galleryCount(a.items.length),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AlbumPage extends StatelessWidget {
  const _AlbumPage({
    required this.album,
    required this.controller,
    required this.onOpen,
  });

  final GalleryAlbum album;
  final GalleryController controller;
  final void Function(List<DeviceMedia>, int) onOpen;

  @override
  Widget build(BuildContext context) {
    final tile = PlatformMetrics.of(context).isDesktop ? 140.0 : 112.0;
    return Scaffold(
      appBar: AppBar(title: Text(album.name.isEmpty ? '—' : album.name)),
      body: GridView.builder(
        padding: const EdgeInsets.all(Gaps.sm),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: tile,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
        ),
        itemCount: album.items.length,
        itemBuilder: (context, i) => _MediaTile(
          media: album.items[i],
          controller: controller,
          onTap: () => onOpen(album.items, i),
          onLongPress: () {},
        ),
      ),
    );
  }
}

/// Thumbnail of a local file. `cacheWidth` keeps memory small on long lists.
class _MediaImage extends StatelessWidget {
  const _MediaImage({required this.media, required this.size});

  final DeviceMedia media;
  final int size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          media.kind == MediaKind.video
              ? Icons.movie_outlined
              : Icons.image_outlined,
          color: scheme.outline,
        ),
      ),
    );
    // Videos have no decodable frame without a plugin: show the placeholder.
    if (media.kind == MediaKind.video) return placeholder;
    return Image.file(
      File(media.path),
      fit: BoxFit.cover,
      cacheWidth: size,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}

class _MediaTile extends StatelessWidget {
  const _MediaTile({
    required this.media,
    required this.controller,
    required this.onTap,
    this.onLongPress,
    this.dragKey,
    this.onDragStart,
    this.onDragMove,
    this.onDragEnd,
  });

  final DeviceMedia media;
  final GalleryController controller;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Set on grid tiles that support press-and-drag selection.
  final GlobalKey? dragKey;
  final VoidCallback? onDragStart;
  final void Function(Offset global)? onDragMove;
  final VoidCallback? onDragEnd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = controller.isSelected(media);
    final tile = InkWell(
      key: Key('gallery-tile-${media.path}'),
      onTap: onTap,
      onLongPress: onDragStart == null ? onLongPress : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _MediaImage(media: media, size: 256),
          if (media.kind == MediaKind.video)
            const Center(
              child: Icon(
                Icons.play_circle_fill,
                color: Colors.white70,
                size: 32,
              ),
            ),
          if (controller.isFavorite(media))
            const Positioned(
              top: 4,
              left: 4,
              child: Icon(Icons.favorite, size: 16, color: Colors.white),
            ),
          Positioned(
            right: 4,
            bottom: 4,
            child: Icon(
              controller.isBackedUp(media)
                  ? Icons.cloud_done
                  : Icons.cloud_off_outlined,
              size: 16,
              color: Colors.white,
              shadows: const [Shadow(blurRadius: 3)],
              semanticLabel: controller.isBackedUp(media) ? 'backed up' : null,
            ),
          ),
          if (selected)
            ColoredBox(
              color: scheme.primary.withValues(alpha: 0.35),
              child: const Align(
                alignment: Alignment.topRight,
                child: Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.check_circle, color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
    if (onDragStart == null) return tile;
    return GestureDetector(
      key: dragKey,
      onLongPressStart: (_) => onDragStart!(),
      onLongPressMoveUpdate: (d) => onDragMove?.call(d.globalPosition),
      onLongPressEnd: (_) => onDragEnd?.call(),
      child: tile,
    );
  }
}
