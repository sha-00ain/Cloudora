import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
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
        Card(
          elevation: 0,
          color: scheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(Gaps.md),
            child: Row(
              children: [
                Icon(
                  Icons.cloud_done_outlined,
                  size: 40,
                  color: scheme.onPrimaryContainer,
                ),
                const SizedBox(width: Gaps.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.homeStorageTitle,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      Text(
                        l.homeStorageSummary(
                          o.totalFiles,
                          formatBytes(o.totalBytes),
                        ),
                        style: TextStyle(color: scheme.onPrimaryContainer),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Gaps.md),
        Text(l.homeCategories, style: theme.textTheme.titleSmall),
        const SizedBox(height: Gaps.sm),
        LayoutBuilder(
          builder: (context, box) {
            final perRow = (box.maxWidth / 150).floor().clamp(2, 6);
            final width = (box.maxWidth - (perRow - 1) * Gaps.sm) / perRow;
            return Wrap(
              spacing: Gaps.sm,
              runSpacing: Gaps.sm,
              children: [
                for (final t in _tiles)
                  SizedBox(
                    width: width,
                    child: _CategoryCard(
                      icon: t.$2,
                      color: t.$3,
                      label: collectionLabel(l, t.$1),
                      count: o.countOf(t.$1),
                      onTap: () => c.showCollection(t.$1),
                    ),
                  ),
              ],
            );
          },
        ),
        if (onBackup != null) ...[
          const SizedBox(height: Gaps.md),
          Card(
            elevation: 0,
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
        if (o.recent.isNotEmpty) ...[
          const SizedBox(height: Gaps.md),
          Row(
            children: [
              Expanded(
                child: Text(l.homeRecent, style: theme.textTheme.titleSmall),
              ),
              TextButton(
                onPressed: () => c.showCollection(SmartCollection.recent),
                child: Text(l.homeSeeAll),
              ),
            ],
          ),
          for (final f in o.recent)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: FileThumb(
                service: c.services.thumbnails,
                file: f,
                size: 40,
                fallback: Icon(iconForRecord(f)),
              ),
              title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(formatBytes(f.size)),
              onTap: () => onOpenFile(f),
            ),
        ],
        const SizedBox(height: Gaps.md),
        Row(
          children: [
            Expanded(
              child: Text(l.homeFolders, style: theme.textTheme.titleSmall),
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
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHigh,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Gaps.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.15),
                child: Icon(icon, color: color),
              ),
              const SizedBox(height: Gaps.sm),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
              Text('$count', style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}
