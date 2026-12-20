import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../app/theme/platform_metrics.dart';
import '../../core/format_bytes.dart';
import '../../domain/index/file_categories.dart';
import '../../domain/index/file_query.dart';
import '../../domain/index/index_models.dart';
import '../../l10n/app_localizations.dart';
import 'collection_labels.dart';
import 'file_thumb.dart';
import 'files_controller.dart';

const _tiles = <(SmartCollection, IconData, Color)>[
  (SmartCollection.images, Icons.image_outlined, Color(0xFF2E7D32)),
  (SmartCollection.videos, Icons.movie_outlined, Color(0xFFC62828)),
  (SmartCollection.audio, Icons.audiotrack_outlined, Color(0xFF6A1B9A)),
  (SmartCollection.documents, Icons.description_outlined, Color(0xFF1565C0)),
  (SmartCollection.archives, Icons.archive_outlined, Color(0xFFEF6C00)),
  (SmartCollection.starred, Icons.star_outline, Color(0xFFF9A825)),
  (SmartCollection.recent, Icons.schedule, Color(0xFF00838F)),
  (SmartCollection.large, Icons.sd_storage_outlined, Color(0xFF4E342E)),
  (SmartCollection.downloads, Icons.download_done_outlined, Color(0xFF455A64)),
  (SmartCollection.trash, Icons.delete_outline, Color(0xFF616161)),
];

IconData iconForRecord(FileRecord f) =>
    switch (categoryOf(f.name, f.mimeType)) {
      FileCategory.image => Icons.image_outlined,
      FileCategory.video => Icons.movie_outlined,
      FileCategory.audio => Icons.audiotrack_outlined,
      FileCategory.document => Icons.description_outlined,
      FileCategory.archive => Icons.archive_outlined,
      FileCategory.other => Icons.insert_drive_file_outlined,
    };

/// The Drive landing screen: storage summary, category cards, recent files
/// and folders, all one tap away.
class DriveHome extends StatelessWidget {
  const DriveHome({
    required this.controller,
    required this.onOpenFile,
    this.onBackup,
    super.key,
  });

  final FilesController controller;
  final void Function(FileRecord file) onOpenFile;

  /// Opens the auto-backup screen (null hides the card).
  final VoidCallback? onBackup;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = controller;
    final o = c.overview;
    return ListView(
      key: const Key('drive-home'),
      padding: const EdgeInsets.all(Gaps.md),
      children: [
        Row(
          children: [
            Icon(Icons.cloud_done_outlined, size: 18, color: scheme.primary),
            const SizedBox(width: Gaps.sm),
            Expanded(
              child: Text(
                l.homeStorageSummary(o.totalFiles, formatBytes(o.totalBytes)),
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: Gaps.md),
        Row(
          children: [
            Expanded(
              child: Text(l.homeRecent, style: theme.textTheme.titleMedium),
            ),
            if (o.recent.isNotEmpty)
              TextButton(
                onPressed: () => c.showCollection(SmartCollection.recent),
                child: Text(l.homeSeeAll),
              ),
          ],
        ),
        if (o.recent.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Gaps.md),
            child: Text(l.homeNoRecent, style: theme.textTheme.bodySmall),
          )
        else
          SizedBox(
            height: PlatformMetrics.of(context).recentHeight,
            child: ListView.separated(
              key: const Key('home-recent'),
              scrollDirection: Axis.horizontal,
              itemCount: o.recent.length,
              separatorBuilder: (_, _) => const SizedBox(width: Gaps.sm),
              itemBuilder: (context, i) => _RecentCard(
                file: o.recent[i],
                controller: c,
                onTap: () => onOpenFile(o.recent[i]),
              ),
            ),
          ),
        const SizedBox(height: Gaps.lg),
        Text(l.homeCategories, style: theme.textTheme.titleMedium),
        const SizedBox(height: Gaps.sm),
        // Every card has the same size on phones and on desktop; the number
        // of columns adapts to the width.
        GridView.extent(
          key: const Key('home-categories'),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          maxCrossAxisExtent: PlatformMetrics.of(context).cardWidth,
          mainAxisExtent: PlatformMetrics.of(context).cardHeight,
          mainAxisSpacing: Gaps.sm,
          crossAxisSpacing: Gaps.sm,
          children: [
            for (final t in _tiles)
              _CategoryCard(
                icon: t.$2,
                color: t.$3,
                label: collectionLabel(l, t.$1),
                count: o.countOf(t.$1),
                onTap: () => c.showCollection(t.$1),
              ),
          ],
        ),
        if (onBackup != null) ...[
          const SizedBox(height: Gaps.lg),
          Card(
            color: scheme.secondaryContainer,
            child: ListTile(
              key: const Key('home-backup'),
              leading: const Icon(Icons.backup_outlined),
              title: Text(l.backupTitle),
              subtitle: Text(l.backupHomeHint),
              trailing: const Icon(Icons.chevron_right),
              onTap: onBackup,
            ),
          ),
        ],
        const SizedBox(height: Gaps.lg),
        Row(
          children: [
            Expanded(
              child: Text(l.homeFolders, style: theme.textTheme.titleMedium),
            ),
            TextButton(
              key: const Key('home-all-files'),
              onPressed: () => c.openFolder(null),
              child: Text(l.collAll),
            ),
          ],
        ),
        if (c.folders.isEmpty)
          Text(l.homeNoFolders, style: theme.textTheme.bodySmall)
        else
          Wrap(
            spacing: Gaps.sm,
            runSpacing: Gaps.xs,
            children: [
              for (final f in c.folders)
                ActionChip(
                  avatar: const Icon(Icons.folder_outlined, size: 18),
                  label: Text(f.name),
                  onPressed: () => c.openFolder(f.id),
                ),
            ],
          ),
        const SizedBox(height: 88), // room for the upload button
      ],
    );
  }
}

/// One recent file: a preview on top, its name below.
class _RecentCard extends StatelessWidget {
  const _RecentCard({
    required this.file,
    required this.controller,
    required this.onTap,
  });

  final FileRecord file;
  final FilesController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recentWidth = PlatformMetrics.of(context).recentWidth;
    return SizedBox(
      width: recentWidth,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ColoredBox(
                color: theme.colorScheme.surfaceContainerHighest,
                child: SizedBox(
                  width: recentWidth,
                  height: recentWidth * 0.75,
                  child: FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: FileThumb(
                      service: controller.services.thumbnails,
                      file: file,
                      size: recentWidth,
                      fallback: Icon(iconForRecord(file)),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(Gaps.sm),
                child: Text(
                  file.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.icon,
    required this.color,
    required this.label,
    required this.count,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Gaps.sm + 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: color.withValues(alpha: 0.15),
                    child: Icon(icon, color: color, size: 18),
                  ),
                  const Spacer(),
                  Text('$count', style: theme.textTheme.titleSmall),
                ],
              ),
              Text(
                label,
                key: const Key('category-label'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
