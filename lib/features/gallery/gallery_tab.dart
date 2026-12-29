import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../app/theme/platform_metrics.dart';
import '../../domain/gallery/gallery_models.dart';
import '../../l10n/app_localizations.dart';
import '../common/fast_scrollbar.dart';
import '../files/file_preview_page.dart';
import '../files/drive_home.dart' show iconForRecord;
import '../files/file_thumb.dart';
import '../settings/settings_controller.dart';
import 'gallery_controller.dart';
import 'gallery_host.dart';
import 'photos_view_page.dart';
import 'gallery_viewer.dart';
import 'media_thumbnail.dart';

/// Photos and videos of this device, with their cloud status: a Google
/// Photos-style timeline that uses the user's Telegram cloud.
class GalleryTab extends StatelessWidget {
  const GalleryTab({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scope = AppScope.of(context);
    if (scope.backupHub == null ||
        scope.mediaScanner == null ||
        scope.galleryPrefs == null) {
      return Center(child: Text(l.galleryNotAvailable));
    }
    // Used on its own (tests): bring our own host.
    if (!GalleryHost.exists(context)) {
      return const GalleryHost(child: GalleryTab());
    }
    final bundle = GalleryHost.maybeOf(context);
    if (bundle == null) return const GalleryLoading();
    return _GalleryBody(key: ObjectKey(bundle), bundle: bundle);
  }
}

class _GalleryBody extends StatefulWidget {
  const _GalleryBody({required this.bundle, super.key});

  final GalleryBundle bundle;

  @override
  State<_GalleryBody> createState() => _GalleryBodyState();
}

class _GalleryBodyState extends State<_GalleryBody> {
  GalleryController get _c0 => widget.bundle.controller;
  SettingsController? _settings;
  final _scroll = ScrollController();
  final _tileKeys = <String, GlobalKey>{};
  String? _dragLast;

  GlobalKey _tileKey(String id) => _tileKeys.putIfAbsent(id, GlobalKey.new);

  /// Press-and-hold, then drag over other tiles to select them (Google
  /// Photos style); the grid scrolls when the finger nears an edge.
  void _dragSelectAt(Offset global) {
    final c = _c0;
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

  final _label = ValueNotifier<String>('');

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateLabel);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateLabel());
  }

  void _updateLabel() {
    if (!mounted) return;
    final c = _c0;
    final max = _scroll.hasClients ? _scroll.position.maxScrollExtent : 0.0;
    final f = max <= 0 ? 0.0 : (_scroll.offset / max).clamp(0.0, 1.0);
    final text = _dateLabel(c, f) ?? '';
    if (_label.value != text) _label.value = text;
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
          controller: _c0,
          items: list,
          initialIndex: index,
          onBackUp: (m) => _backUp(() => _c0.backUp(only: [m])),
        ),
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = AppScope.of(context).settings;
    _settings = settings;
  }

  @override
  void dispose() {
    _scroll.removeListener(_updateLabel);
    _scroll.dispose();
    _label.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c0;
    return ListenableBuilder(
      listenable: Listenable.merge([c, widget.bundle.runner]),
      builder: (context, _) {
        final l = AppLocalizations.of(context);
        return Column(
          children: [
            if (c.selecting) _header(context, c, l),
            Expanded(
              child: c.loading && c.items.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : Stack(
                      children: [
                        RefreshIndicator(
                          onRefresh: c.refresh,
                          child: FastScrollbar(
                            controller: _scroll,
                            labelAt: (f) => _dateLabel(c, f),
                            topInset: 56,
                            child: _timeline(context, c, l),
                          ),
                        ),
                        Positioned(
                          top: 8,
                          left: 12,
                          child: _DatePill(
                            label: _label,
                            onMore: _openPhotosView,
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  void _openPhotosView() => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const PhotosViewPage()));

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
    return const SizedBox.shrink();
  }

  // ------------------------------------------------------------- timeline

  String? _dateLabel(GalleryController c, double fraction) {
    final sections = c.sections;
    if (sections.isEmpty) return null;
    final total = sections.fold<int>(0, (n, s) => n + s.items.length);
    var target = (fraction * total).floor();
    for (final s in sections) {
      if (target < s.items.length) {
        return _friendlyDay(s.day);
      }
      target -= s.items.length;
    }
    return _friendlyDay(sections.last.day);
  }

  String _friendlyDay(DateTime day) {
    final l = AppLocalizations.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(day.year, day.month, day.day);
    if (d == today) return l.photosToday;
    if (d == today.subtract(const Duration(days: 1))) return l.photosYesterday;
    final locale = Localizations.localeOf(context).toString();
    return d.year == now.year
        ? DateFormat.MMMEd(locale).format(d)
        : DateFormat.yMMMd(locale).format(d);
  }

  Widget _timeline(
    BuildContext context,
    GalleryController c,
    AppLocalizations l,
  ) {
    final theme = Theme.of(context);
    final settings = AppScope.of(context).settings;
    final tile = photosTileExtent(context);
    final showDates = settings.flag('photos.dates', fallback: true);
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
                      child: MediaTile(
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
          if (showDates)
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
              itemBuilder: (context, i) => MediaTile(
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
                      controller: widget.bundle.drive,
                      file: cloudOnly[i],
                      siblings: cloudOnly,
                      index: i,
                    ),
                  ),
                ),
                child: FileThumb(
                  service: widget.bundle.drive.services.thumbnails,
                  file: cloudOnly[i],
                  size: tile,
                  fallback: Icon(iconForRecord(cloudOnly[i])),
                ),
              ),
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 110)),
      ],
    );
  }
}

class AlbumPage extends StatelessWidget {
  const AlbumPage({
    required this.album,
    required this.controller,
    required this.onOpen,
  });

  final GalleryAlbum album;
  final GalleryController controller;
  final void Function(List<DeviceMedia>, int) onOpen;

  @override
  Widget build(BuildContext context) {
    final tile = photosTileExtent(context);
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
        itemBuilder: (context, i) => MediaTile(
          media: album.items[i],
          controller: controller,
          onTap: () => onOpen(album.items, i),
          onLongPress: () {},
        ),
      ),
    );
  }
}

/// Thumbnail of a local file (photo or video frame).
class MediaImage extends StatelessWidget {
  const MediaImage({required this.media, required this.size});

  final DeviceMedia media;
  final int size;

  @override
  Widget build(BuildContext context) =>
      MediaThumbnail(media: media, size: size);
}

class MediaTile extends StatelessWidget {
  const MediaTile({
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
          MediaImage(media: media, size: 256),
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
          if (AppScope.of(
            context,
          ).settings.flag('photos.cloudIcons', fallback: true))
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
                semanticLabel: controller.isBackedUp(media)
                    ? 'backed up'
                    : null,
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

/// The floating "Today ⋮" pill over the grid: the date of what is on screen
/// and a shortcut to the Photos view settings.
class _DatePill extends StatelessWidget {
  const _DatePill({required this.label, required this.onMore});

  final ValueListenable<String> label;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<String>(
      valueListenable: label,
      builder: (context, text, _) {
        if (text.isEmpty) return const SizedBox.shrink();
        return Material(
          key: const Key('photos-date-pill'),
          color: scheme.surfaceContainerHighest,
          elevation: 3,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(text, style: Theme.of(context).textTheme.titleSmall),
                IconButton(
                  key: const Key('photos-date-more'),
                  icon: const Icon(Icons.more_vert),
                  onPressed: onMore,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Tile size of the Photos grid for the chosen layout (Comfortable, Day,
/// Month) and screen.
double photosTileExtent(BuildContext context) {
  final desktop = PlatformMetrics.of(context).isDesktop;
  final base = switch (AppScope.of(
    context,
  ).settings.text('photos.layout', fallback: 'day')) {
    'comfortable' => 170.0,
    'month' => 78.0,
    _ => 112.0,
  };
  return desktop ? base * 1.25 : base;
}
