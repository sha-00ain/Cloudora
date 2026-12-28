import 'dart:io';

import 'package:flutter/material.dart';

import '../../data/io/video_thumbnailer.dart';
import '../../domain/gallery/gallery_models.dart';

/// Thumbnail of a local file. `cacheWidth` keeps memory small on long lists;
/// videos show a real frame (see [VideoThumbnailer]).
class MediaThumbnail extends StatelessWidget {
  const MediaThumbnail({required this.media, required this.size, super.key});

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
    if (media.kind == MediaKind.video) {
      return FutureBuilder<String?>(
        future: VideoThumbnailer.instance.thumbFor(
          media.path,
          media.modified,
          size,
        ),
        builder: (context, snap) {
          final path = snap.data;
          if (path == null) return placeholder;
          return Image.file(
            File(path),
            fit: BoxFit.cover,
            cacheWidth: size,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => placeholder,
          );
        },
      );
    }
    return Image.file(
      File(media.path),
      fit: BoxFit.cover,
      cacheWidth: size,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}
