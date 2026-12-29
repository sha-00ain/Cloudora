import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/gallery/gallery_models.dart';
import '../../l10n/app_localizations.dart';
import 'gallery_host.dart';
import 'gallery_tab.dart';
import 'gallery_viewer.dart';
import 'media_thumbnail.dart';

/// The smart collections people can pin.
enum CollectionKind {
  favorites,
  videos,
  screenshots,
  notBackedUp,
  backedUp,
  trash,
}

extension CollectionKindUi on CollectionKind {
  IconData get icon => switch (this) {
    CollectionKind.favorites => Icons.star_border,
    CollectionKind.videos => Icons.play_circle_outline,
    CollectionKind.screenshots => Icons.smartphone,
    CollectionKind.notBackedUp => Icons.cloud_off_outlined,
    CollectionKind.backedUp => Icons.cloud_done_outlined,
    CollectionKind.trash => Icons.delete_outline,
  };

  String label(AppLocalizations l) => switch (this) {
    CollectionKind.favorites => l.galleryFilterFavorites,
    CollectionKind.videos => l.galleryFilterVideos,
    CollectionKind.screenshots => l.collScreenshots,
    CollectionKind.notBackedUp => l.galleryFilterNotBackedUp,
    CollectionKind.backedUp => l.galleryFilterBackedUp,
    CollectionKind.trash => l.collTrash,
  };
}

const _pinKey = 'collections.pinned';

List<CollectionKind> pinnedCollections(String stored) {
  final names = stored.isEmpty
      ? const ['favorites', 'screenshots', 'trash']
      : stored == '-'
      ? const <String>[]
      : stored.split(',');
  return [
    for (final n in names)
      for (final k in CollectionKind.values)
        if (k.name == n) k,
  ];
}

/// Media of one smart collection.
List<DeviceMedia> collectionItems(GalleryBundle b, CollectionKind k) {
  final c = b.controller;
  return switch (k) {
    CollectionKind.favorites => [
      for (final m in c.items)
        if (c.isFavorite(m)) m,
    ],
    CollectionKind.videos => [
      for (final m in c.items)
        if (m.kind == MediaKind.video) m,
    ],
    CollectionKind.screenshots => [
      for (final m in c.items)
        if (m.folder.toLowerCase().contains('screenshot') ||
            m.name.toLowerCase().startsWith('screenshot'))
          m,
    ],
    CollectionKind.notBackedUp => [
      for (final m in c.items)
        if (!c.isBackedUp(m)) m,
    ],
    CollectionKind.backedUp => [
      for (final m in c.items)
        if (c.isBackedUp(m)) m,
    ],
    CollectionKind.trash => const [],
  };
}

/// A plain grid of media with a title (a collection or an album).
class MediaListPage extends StatelessWidget {
  const MediaListPage({
    required this.title,
    required this.bundle,
    required this.items,
    super.key,
  });

  final String title;
  final GalleryBundle bundle;
  final List<DeviceMedia> items;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = bundle.controller;
    final tile = photosTileExtent(context);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: items.isEmpty
          ? Center(child: Text(l.galleryNoMatches))
          : GridView.builder(
              key: const Key('media-list-grid'),
              padding: const EdgeInsets.all(Gaps.sm),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: tile,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
              ),
              itemCount: items.length,
              itemBuilder: (context, i) => MediaTile(
                media: items[i],
                controller: c,
                onLongPress: () {},
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => GalleryViewer(
                      controller: c,
                      items: items,
                      initialIndex: i,
                      onBackUp: (m) => c.backUp(only: [m]),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Collections tab: pinned shortcuts, folders of this device and the list of
/// smart collections.
class CollectionsPage extends StatelessWidget {
  const CollectionsPage({required this.onOpenTrash, super.key});

  /// Switches to Drive and shows its trash.
  final VoidCallback onOpenTrash;

  @override
  Widget build(BuildContext context) {
    final bundle = GalleryHost.maybeOf(context);
    final l = AppLocalizations.of(context);
    if (AppScope.of(context).mediaScanner == null) {
      return Center(child: Text(l.galleryNotAvailable));
    }
    if (bundle == null) return const GalleryLoading();
    final settings = AppScope.of(context).settings;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([bundle.controller, settings]),
      builder: (context, _) {
        final pinned = pinnedCollections(settings.text(_pinKey));
        final albums = GalleryLogic.albumsOf(bundle.controller.items);
        void open(CollectionKind k) {
          if (k == CollectionKind.trash) {
            onOpenTrash();
            return;
          }
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MediaListPage(
                title: k.label(l),
                bundle: bundle,
                items: collectionItems(bundle, k),
              ),
            ),
          );
        }

        return ListView(
          key: const Key('collections-list'),
          padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.md, 110),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(l.collPinned, style: theme.textTheme.titleMedium),
                ),
                TextButton(
                  key: const Key('collections-edit'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CollectionsEditPage(),
                    ),
                  ),
                  child: Text(l.collEdit),
                ),
              ],
            ),
            SizedBox(
              height: 104,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final k in pinned)
                    Padding(
                      padding: const EdgeInsets.only(right: Gaps.sm),
                      child: InkWell(
                        key: Key('pinned-${k.name}'),
                        borderRadius: BorderRadius.circular(24),
                        onTap: () => open(k),
                        child: Container(
                          width: 100,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(k.icon, size: 28),
                              const SizedBox(height: 8),
                              Text(
                                k.label(l),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  InkWell(
                    key: const Key('pinned-add'),
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const CollectionsEditPage(),
                      ),
                    ),
                    child: Container(
                      width: 100,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: theme.colorScheme.outlineVariant,
                        ),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: const Icon(Icons.add),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Gaps.lg),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l.collOnDevice,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (albums.length > 3)
                  TextButton(
                    key: const Key('collections-view-all'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            _AllAlbumsPage(bundle: bundle, albums: albums),
                      ),
                    ),
                    child: Text(l.collViewAll),
                  ),
              ],
            ),
            if (albums.isEmpty)
              Padding(
                padding: const EdgeInsets.all(Gaps.md),
                child: Text(l.galleryNoMatches),
              )
            else
              SizedBox(
                height: 150,
                child: ListView(
                  key: const Key('collections-albums'),
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final a in albums)
                      _AlbumCard(album: a, bundle: bundle),
                  ],
                ),
              ),
            const SizedBox(height: Gaps.lg),
            for (final k in CollectionKind.values)
              ListTile(
                key: Key('collection-${k.name}'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(k.icon),
                title: Text(k.label(l)),
                onTap: () => open(k),
              ),
          ],
        );
      },
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({required this.album, required this.bundle});

  final GalleryAlbum album;
  final GalleryBundle bundle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: Gaps.sm),
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MediaListPage(
            title: album.name.isEmpty ? '—' : album.name,
            bundle: bundle,
            items: album.items,
          ),
        ),
      ),
      child: SizedBox(
        width: 112,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: SizedBox.expand(
                  child: MediaThumbnail(media: album.cover, size: 256),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              album.name.isEmpty ? '—' : album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    ),
  );
}

class _AllAlbumsPage extends StatelessWidget {
  const _AllAlbumsPage({required this.bundle, required this.albums});

  final GalleryBundle bundle;
  final List<GalleryAlbum> albums;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.collOnDevice)),
      body: GridView.builder(
        padding: const EdgeInsets.all(Gaps.md),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 170,
          mainAxisSpacing: Gaps.sm,
          crossAxisSpacing: Gaps.sm,
          childAspectRatio: 0.85,
        ),
        itemCount: albums.length,
        itemBuilder: (_, i) => _AlbumCard(album: albums[i], bundle: bundle),
      ),
    );
  }
}

/// Edit pinned collections: unpin the pinned ones, pick more below.
class CollectionsEditPage extends StatelessWidget {
  const CollectionsEditPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final settings = AppScope.of(context).settings;
    final theme = Theme.of(context);
    void save(List<CollectionKind> list) => settings.setPref(
      _pinKey,
      list.isEmpty ? '-' : list.map((k) => k.name).join(','),
    );
    return Scaffold(
      appBar: AppBar(title: Text(l.collPinned)),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final pinned = pinnedCollections(settings.text(_pinKey));
          final rest = [
            for (final k in CollectionKind.values)
              if (!pinned.contains(k)) k,
          ];
          return ListView(
            padding: const EdgeInsets.all(Gaps.md),
            children: [
              for (final k in pinned)
                Card(
                  key: Key('edit-pinned-${k.name}'),
                  color: theme.colorScheme.secondaryContainer,
                  child: ListTile(
                    leading: Icon(k.icon),
                    title: Text(k.label(l)),
                    trailing: FilledButton.tonal(
                      key: Key('unpin-${k.name}'),
                      onPressed: () => save([...pinned]..remove(k)),
                      child: Text(l.collUnpin),
                    ),
                  ),
                ),
              if (rest.isNotEmpty) ...[
                const SizedBox(height: Gaps.md),
                Text(l.collSelectToPin, style: theme.textTheme.titleSmall),
                for (final k in rest)
                  ListTile(
                    key: Key('pin-${k.name}'),
                    leading: Icon(k.icon),
                    title: Text(k.label(l)),
                    trailing: const Icon(Icons.push_pin_outlined),
                    onTap: () => save([...pinned, k]),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}
