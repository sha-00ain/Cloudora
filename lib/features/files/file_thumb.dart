import 'dart:io';

import 'package:flutter/material.dart';

import '../../domain/index/file_categories.dart';
import '../../domain/index/index_models.dart';
import '../../domain/preview/thumbnail_service.dart';

/// A square thumbnail for images and videos; [fallback] (the type icon) while
/// loading, when there is none, or for other file types.
class FileThumb extends StatefulWidget {
  const FileThumb({
    required this.service,
    required this.file,
    required this.size,
    required this.fallback,
    super.key,
  });

  final ThumbnailService? service;
  final FileRecord file;
  final double size;
  final Widget fallback;

  @override
  State<FileThumb> createState() => _FileThumbState();
}

class _FileThumbState extends State<FileThumb> {
  Future<String?>? _path;

  static bool _wants(FileRecord f) {
    if (f.state != FileState.present) return false;
    final c = categoryOf(f.name, f.mimeType);
    return c == FileCategory.image || c == FileCategory.video;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(FileThumb old) {
    super.didUpdateWidget(old);
    if (old.file.remote != widget.file.remote) _load();
  }

  void _load() {
    final s = widget.service;
    _path = s != null && _wants(widget.file) ? s.pathFor(widget.file) : null;
  }

  @override
  Widget build(BuildContext context) {
    final future = _path;
    if (future == null) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: Center(child: widget.fallback),
      );
    }
    return FutureBuilder<String?>(
      future: future,
      builder: (context, snap) {
        final path = snap.data;
        if (path == null) {
          return SizedBox(
            width: widget.size,
            height: widget.size,
            child: Center(child: widget.fallback),
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: Image.file(
              File(path),
              fit: BoxFit.cover,
              cacheWidth: (widget.size * 2).round(),
              errorBuilder: (context, error, stack) =>
                  Center(child: widget.fallback),
            ),
          ),
        );
      },
    );
  }
}
