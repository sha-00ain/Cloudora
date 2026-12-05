import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../core/format_bytes.dart';
import '../../domain/gallery/gallery_models.dart';
import '../../l10n/app_localizations.dart';
import '../files/media_viewers.dart';
import 'gallery_controller.dart';

/// Full-screen viewer: swipe between items, pinch to zoom photos, play
/// videos, mark favourite, back up, and see the details.
class GalleryViewer extends StatefulWidget {
  const GalleryViewer({
    required this.controller,
    required this.items,
    required this.initialIndex,
    required this.onBackUp,
    super.key,
  });

  final GalleryController controller;
  final List<DeviceMedia> items;
  final int initialIndex;
  final void Function(DeviceMedia) onBackUp;

  @override
  State<GalleryViewer> createState() => _GalleryViewerState();
}

class _GalleryViewerState extends State<GalleryViewer> {
  late final PageController _page = PageController(
    initialPage: widget.initialIndex.clamp(0, widget.items.length - 1),
  );
  late int _index = _page.initialPage;

  DeviceMedia get _current => widget.items[_index];

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _showInfo() {
    final l = AppLocalizations.of(context);
    final m = _current;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gaps.lg, 0, Gaps.lg, Gaps.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(m.name, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: Gaps.sm),
              Text(
                '${l.galleryDate}: ${m.modified.toLocal()}'.split('.').first,
              ),
              Text('${l.gallerySize}: ${formatBytes(m.size)}'),
              Text('${l.galleryFolder}: ${m.folder}'),
              Text('${l.galleryPath}: ${m.path}'),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final m = _current;
        final backedUp = widget.controller.isBackedUp(m);
        final fav = widget.controller.isFavorite(m);
        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(m.name, overflow: TextOverflow.ellipsis),
            actions: [
              IconButton(
                key: const Key('viewer-favorite'),
                tooltip: l.galleryFavorite,
                icon: Icon(fav ? Icons.favorite : Icons.favorite_border),
                onPressed: () => widget.controller.toggleFavorite(m),
              ),
              IconButton(
                key: const Key('viewer-backup'),
                tooltip: backedUp ? l.galleryBackedUp : l.galleryBackUpSelected,
                icon: Icon(
                  backedUp ? Icons.cloud_done : Icons.cloud_upload_outlined,
                ),
                onPressed: backedUp ? null : () => widget.onBackUp(m),
              ),
              IconButton(
                key: const Key('viewer-info'),
                tooltip: l.galleryInfo,
                icon: const Icon(Icons.info_outline),
                onPressed: _showInfo,
              ),
            ],
          ),
          body: PageView.builder(
            controller: _page,
            itemCount: widget.items.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) {
              final item = widget.items[i];
              if (item.kind == MediaKind.video) {
                return MediaViewer(
                  key: ValueKey(item.path),
                  source: item.path,
                  audio: false,
                );
              }
              return InteractiveViewer(
                minScale: 1,
                maxScale: 6,
                child: Center(
                  child: Image.file(
                    File(item.path),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white54,
                      size: 64,
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
