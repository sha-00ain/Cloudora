import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../domain/index/file_query.dart';
import '../../domain/index/tags.dart';
import '../../l10n/app_localizations.dart';
import 'collection_labels.dart';
import 'files_controller.dart';

const _icons = <SmartCollection, IconData>{
  SmartCollection.starred: Icons.star_outline,
  SmartCollection.recent: Icons.schedule,
  SmartCollection.images: Icons.image_outlined,
  SmartCollection.documents: Icons.description_outlined,
  SmartCollection.videos: Icons.movie_outlined,
  SmartCollection.audio: Icons.audiotrack_outlined,
  SmartCollection.archives: Icons.archive_outlined,
  SmartCollection.large: Icons.sd_storage_outlined,
  SmartCollection.downloads: Icons.download_done_outlined,
  SmartCollection.missing: Icons.cloud_off_outlined,
  SmartCollection.trash: Icons.delete_outline,
};

/// Wide layout: a permanent side panel with collections and tags.
class CollectionsPanel extends StatelessWidget {
  const CollectionsPanel({
    required this.controller,
    required this.onTagMenu,
    super.key,
  });

  final FilesController controller;
  final void Function(Tag tag) onTagMenu;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = controller;
    final theme = Theme.of(context);
    return SizedBox(
      width: 232,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
        children: [
          if (c.homeEnabled)
            ListTile(
              dense: true,
              leading: const Icon(Icons.home_outlined),
              title: Text(l.navHome),
              selected: c.showingHome,
              onTap: c.goHome,
            ),
          ListTile(
            dense: true,
            leading: const Icon(Icons.folder_outlined),
            title: Text(l.collAll),
            selected: c.inFolderView && !c.showingHome,
            onTap: () => c.openFolder(null),
          ),
          for (final s in SmartCollection.values)
            ListTile(
              dense: true,
              leading: Icon(_icons[s]),
              title: Text(collectionLabel(l, s)),
              selected: c.collection == s,
              onTap: () => c.showCollection(s),
            ),
          if (c.tags.isNotEmpty) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.xs, Gaps.md, 0),
              child: Text(l.tagsTitle, style: theme.textTheme.labelLarge),
            ),
            for (final t in c.tags)
              ListTile(
                dense: true,
                leading: const Icon(Icons.sell_outlined),
                title: Text(
                  t.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text('${t.fileCount}'),
                selected: c.tagId == t.id,
                onTap: () => c.showTag(t.id),
                onLongPress: () => onTagMenu(t),
              ),
          ],
        ],
      ),
    );
  }
}

/// Narrow layout: one horizontally scrolling row of chips.
class CollectionsChips extends StatelessWidget {
  const CollectionsChips({
    required this.controller,
    required this.onTagMenu,
    super.key,
  });

  final FilesController controller;
  final void Function(Tag tag) onTagMenu;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = controller;
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Gaps.sm, vertical: 6),
        children: [
          if (c.homeEnabled)
            _chip(l.navHome, Icons.home_outlined, c.showingHome, c.goHome),
          _chip(
            l.collAll,
            Icons.folder_outlined,
            c.inFolderView && !c.showingHome,
            () => c.openFolder(null),
          ),
          for (final s in SmartCollection.values)
            _chip(
              collectionLabel(l, s),
              _icons[s]!,
              c.collection == s,
              () => c.showCollection(s),
            ),
          for (final t in c.tags)
            GestureDetector(
              onLongPress: () => onTagMenu(t),
              child: _chip(
                t.name,
                Icons.sell_outlined,
                c.tagId == t.id,
                () => c.showTag(t.id),
              ),
            ),
        ],
      ),
    );
  }

  Widget _chip(String label, IconData icon, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        avatar: Icon(icon, size: 18),
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
      ),
    );
  }
}
