import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/gallery/gallery_models.dart';
import '../../l10n/app_localizations.dart';
import 'collections_page.dart';
import 'gallery_host.dart';
import 'gallery_tab.dart';

/// Search: a tip, the quick collections and a field at the bottom. Matches
/// file names, folders and dates ("May 2024", "12 Dec").
class PhotosSearchPage extends StatefulWidget {
  const PhotosSearchPage({super.key});

  @override
  State<PhotosSearchPage> createState() => _PhotosSearchPageState();
}

class _PhotosSearchPageState extends State<PhotosSearchPage> {
  final _text = TextEditingController();
  var _query = '';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  List<DeviceMedia> _results(GalleryBundle b, String locale) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    bool matches(DeviceMedia m) {
      if (m.name.toLowerCase().contains(q) ||
          m.folder.toLowerCase().contains(q)) {
        return true;
      }
      final d = m.modified;
      return DateFormat.yMMMMd(locale).format(d).toLowerCase().contains(q) ||
          DateFormat.yMMMM(locale).format(d).toLowerCase().contains(q) ||
          DateFormat.MMMEd(locale).format(d).toLowerCase().contains(q);
    }

    return [
      for (final m in b.controller.items)
        if (matches(m)) m,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final bundle = GalleryHost.maybeOf(context);
    final locale = Localizations.localeOf(context).toString();
    if (AppScope.of(context).mediaScanner == null || bundle == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(l.galleryNotAvailable)),
      );
    }
    return Scaffold(
      appBar: AppBar(),
      body: ListenableBuilder(
        listenable: bundle.controller,
        builder: (context, _) {
          final results = _results(bundle, locale);
          final searching = _query.trim().isNotEmpty;
          final tile = photosTileExtent(context);
          return Column(
            children: [
              Expanded(
                child: searching
                    ? (results.isEmpty
                          ? Center(
                              child: Text(
                                l.galleryNoMatches,
                                key: const Key('search-empty'),
                              ),
                            )
                          : GridView.builder(
                              key: const Key('search-results'),
                              padding: const EdgeInsets.all(Gaps.sm),
                              gridDelegate:
                                  SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: tile,
                                    mainAxisSpacing: 2,
                                    crossAxisSpacing: 2,
                                  ),
                              itemCount: results.length,
                              itemBuilder: (context, i) => MediaTile(
                                media: results[i],
                                controller: bundle.controller,
                                onLongPress: () {},
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => MediaListPage(
                                      title: _query,
                                      bundle: bundle,
                                      items: results,
                                    ),
                                  ),
                                ),
                              ),
                            ))
                    : ListView(
                        padding: const EdgeInsets.all(Gaps.md),
                        children: [
                          Card(
                            margin: EdgeInsets.zero,
                            color: theme.colorScheme.secondaryContainer,
                            child: Padding(
                              padding: const EdgeInsets.all(Gaps.md),
                              child: Row(
                                children: [
                                  const Icon(Icons.lightbulb_outline),
                                  const SizedBox(width: Gaps.sm),
                                  Expanded(child: Text(l.searchTip)),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: Gaps.sm),
                          for (final k in CollectionKind.values.where(
                            (k) => k != CollectionKind.trash,
                          ))
                            ListTile(
                              key: Key('search-${k.name}'),
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(k.icon),
                              title: Text(k.label(l)),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => MediaListPage(
                                    title: k.label(l),
                                    bundle: bundle,
                                    items: collectionItems(bundle, k),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Gaps.md,
                    Gaps.xs,
                    Gaps.md,
                    Gaps.md,
                  ),
                  child: TextField(
                    key: const Key('photos-search-field'),
                    controller: _text,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: l.searchPhotosHint,
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(28),
                        borderSide: BorderSide.none,
                      ),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              key: const Key('photos-search-clear'),
                              icon: const Icon(Icons.close),
                              onPressed: () {
                                _text.clear();
                                setState(() => _query = '');
                              },
                            ),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
