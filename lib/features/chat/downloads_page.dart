import 'package:flutter/material.dart';

import '../../core/format_bytes.dart';
import '../../data/io/external_opener.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'download_manager.dart';

IconData downloadIcon(MessageKind kind) => switch (kind) {
  MessageKind.photo => Icons.image_outlined,
  MessageKind.video => Icons.movie_outlined,
  MessageKind.audio || MessageKind.voice => Icons.audiotrack_outlined,
  _ => Icons.insert_drive_file_outlined,
};

/// Everything downloaded from chats: progress, cancel, open, save, retry.
class DownloadsPage extends StatelessWidget {
  const DownloadsPage({required this.manager, super.key});
  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        final items = manager.items;
        return Scaffold(
          appBar: AppBar(
            title: Text(l.downloadsTitle),
            actions: [
              if (items.any((i) => i.state != DownloadState.downloading))
                TextButton(
                  key: const Key('downloads-clear'),
                  onPressed: manager.clearFinished,
                  child: Text(l.downloadsClear),
                ),
            ],
          ),
          body: items.isEmpty
              ? Center(
                  child: Text(
                    l.downloadsEmpty,
                    key: const Key('downloads-empty'),
                  ),
                )
              : ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) =>
                      _Row(manager: manager, item: items[i]),
                ),
        );
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.manager, required this.item});
  final DownloadManager manager;
  final DownloadItem item;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final String sub;
    Widget? trailing;
    switch (item.state) {
      case DownloadState.downloading:
        sub = item.size > 0
            ? l.downloadProgress(
                formatBytes(item.downloaded),
                formatBytes(item.size),
              )
            : formatBytes(item.downloaded);
        trailing = IconButton(
          key: Key('download-cancel-${item.fileId}'),
          tooltip: l.downloadCancel,
          icon: const Icon(Icons.close),
          onPressed: () => manager.cancel(item.fileId),
        );
      case DownloadState.done:
        sub = item.savedTo != null
            ? l.downloadSavedTo(item.savedTo!)
            : formatBytes(item.size);
        trailing = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: Key('download-save-${item.fileId}'),
              tooltip: l.downloadSaveCopy,
              icon: const Icon(Icons.save_alt),
              onPressed: () async {
                final done = await manager.saveCopy(item.fileId);
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      done == null
                          ? l.downloadSaveFailed
                          : l.downloadSavedTo(done),
                    ),
                  ),
                );
              },
            ),
            IconButton(
              key: Key('download-open-${item.fileId}'),
              tooltip: l.downloadOpen,
              icon: const Icon(Icons.open_in_new),
              onPressed: () async {
                final path = item.path;
                if (path == null || !await openWithSystem(path)) {
                  messenger.showSnackBar(
                    SnackBar(content: Text(l.previewNoApp)),
                  );
                }
              },
            ),
          ],
        );
      case DownloadState.failed:
        sub = l.downloadFailed;
        trailing = IconButton(
          key: Key('download-retry-${item.fileId}'),
          tooltip: l.downloadRetry,
          icon: const Icon(Icons.refresh),
          onPressed: () => manager.retry(item.fileId),
        );
      case DownloadState.cancelled:
        sub = l.downloadCancelled;
        trailing = IconButton(
          key: Key('download-retry-${item.fileId}'),
          tooltip: l.downloadRetry,
          icon: const Icon(Icons.refresh),
          onPressed: () => manager.retry(item.fileId),
        );
    }
    return ListTile(
      key: Key('download-${item.fileId}'),
      leading: Icon(downloadIcon(item.kind)),
      title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(sub, style: theme.textTheme.bodySmall),
          if (item.state == DownloadState.downloading)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: LinearProgressIndicator(value: item.fraction),
            ),
        ],
      ),
      trailing: trailing,
    );
  }
}
