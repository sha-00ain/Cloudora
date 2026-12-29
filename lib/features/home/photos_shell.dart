import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../l10n/app_localizations.dart';
import '../files/files_controller.dart' show SmartCollection;
import '../files/files_tab.dart';
import '../gallery/collections_page.dart';
import '../gallery/gallery_host.dart';
import '../gallery/gallery_tab.dart';
import '../gallery/photos_search_page.dart';
import 'photos_top_bar.dart';

enum _Tab { photos, collections, drive }

/// Front page of Cloudora Drive, laid out like Google Photos: a bar on top,
/// a floating bar at the bottom (Photos, Collections, Drive and a round
/// Search button). Wide windows get a navigation rail instead.
class PhotosShell extends StatefulWidget {
  const PhotosShell({super.key});

  @override
  State<PhotosShell> createState() => _PhotosShellState();
}

class _PhotosShellState extends State<PhotosShell> {
  static const double _wide = 840;
  _Tab? _tab;

  bool get _hasGallery => AppScope.of(context).mediaScanner != null;

  _Tab get _current => _tab ?? (_hasGallery ? _Tab.photos : _Tab.drive);

  void _select(_Tab t) => setState(() => _tab = t);

  void _openSearch() => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const PhotosSearchPage()));

  void _openTrash(BuildContext hostContext) {
    final bundle = GalleryHost.maybeOf(hostContext);
    setState(() => _tab = _Tab.drive);
    bundle?.drive.showCollection(SmartCollection.trash);
  }

  Widget _body(BuildContext context) {
    final current = _current;
    return Column(
      children: [
        const PhotosTopBar(),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Drive stays mounted: it owns the backup runner and transfers.
              Offstage(
                key: const ValueKey('drive'),
                offstage: current != _Tab.drive,
                child: const FilesTab(),
              ),
              if (current == _Tab.photos)
                const GalleryTab(key: ValueKey('photos')),
              if (current == _Tab.collections)
                CollectionsPage(
                  key: const ValueKey('collections'),
                  onOpenTrash: () => _openTrash(context),
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final current = _current;
    final dest = <(_Tab, IconData, IconData, String)>[
      (_Tab.photos, Icons.photo_outlined, Icons.photo, l.navPhotos),
      (
        _Tab.collections,
        Icons.collections_bookmark_outlined,
        Icons.collections_bookmark,
        l.navCollections,
      ),
      (_Tab.drive, Icons.cloud_outlined, Icons.cloud, l.navFiles),
    ];
    final index = dest.indexWhere((d) => d.$1 == current);
    return GalleryHost(
      child: Builder(
        builder: (context) => LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth >= _wide) {
              return Scaffold(
                body: SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      NavigationRail(
                        selectedIndex: index,
                        onDestinationSelected: (i) => _select(dest[i].$1),
                        labelType: NavigationRailLabelType.all,
                        trailing: Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: IconButton.filledTonal(
                            key: const Key('nav-search'),
                            tooltip: l.navSearch,
                            icon: const Icon(Icons.search),
                            onPressed: _openSearch,
                          ),
                        ),
                        destinations: [
                          for (final d in dest)
                            NavigationRailDestination(
                              icon: Icon(d.$2),
                              selectedIcon: Icon(d.$3),
                              label: Text(d.$4),
                            ),
                        ],
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: _body(context)),
                    ],
                  ),
                ),
              );
            }
            final scheme = Theme.of(context).colorScheme;
            return Scaffold(
              extendBody: true,
              body: SafeArea(bottom: false, child: _body(context)),
              bottomNavigationBar: SafeArea(
                minimum: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Material(
                        key: const Key('floating-nav'),
                        elevation: 4,
                        color: scheme.surfaceContainer,
                        shadowColor: Colors.black54,
                        borderRadius: BorderRadius.circular(32),
                        clipBehavior: Clip.antiAlias,
                        child: NavigationBarTheme(
                          data: const NavigationBarThemeData(
                            height: 60,
                            backgroundColor: Colors.transparent,
                            elevation: 0,
                            indicatorShape: StadiumBorder(),
                            labelBehavior:
                                NavigationDestinationLabelBehavior.alwaysShow,
                          ),
                          child: NavigationBar(
                            selectedIndex: index,
                            onDestinationSelected: (i) => _select(dest[i].$1),
                            destinations: [
                              for (final d in dest)
                                NavigationDestination(
                                  icon: Icon(d.$2),
                                  selectedIcon: Icon(d.$3),
                                  label: d.$4,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Material(
                      elevation: 4,
                      color: scheme.surfaceContainer,
                      shape: const CircleBorder(),
                      child: IconButton(
                        key: const Key('nav-search'),
                        tooltip: l.navSearch,
                        iconSize: 28,
                        padding: const EdgeInsets.all(16),
                        icon: const Icon(Icons.search),
                        onPressed: _openSearch,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
