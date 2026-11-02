import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../app/theme/cloudora_theme.dart';

/// Plays a local video or audio file inside the app (libmpv via media_kit).
class MediaViewer extends StatefulWidget {
  const MediaViewer({required this.source, required this.audio, super.key});

  /// A local file path or a `http://127.0.0.1` streaming URL.
  final String source;
  final bool audio;

  @override
  State<MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<MediaViewer> {
  late final Player _player = Player();
  late final VideoController _video = VideoController(_player);
  String? _error;

  @override
  void initState() {
    super.initState();
    _player.stream.error.listen((e) {
      if (mounted && e.isNotEmpty) setState(() => _error = e);
    });
    _player.open(Media(widget.source));
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = Video(controller: _video);
    if (!widget.audio) {
      return Stack(
        children: [
          video,
          if (_error != null)
            Align(
              alignment: Alignment.topCenter,
              child: Container(
                color: Colors.black54,
                padding: const EdgeInsets.all(Gaps.sm),
                child: SelectableText(
                  _error!,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
        ],
      );
    }
    return Column(
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(Gaps.md),
            child: SelectableText(_error!),
          ),
        Padding(
          padding: const EdgeInsets.all(Gaps.lg),
          child: Icon(
            Icons.audiotrack_outlined,
            size: 72,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
        Expanded(child: video),
      ],
    );
  }
}

/// Shows a local PDF inside the app (PDFium via pdfrx).
class PdfPane extends StatelessWidget {
  const PdfPane({required this.path, super.key});

  final String path;

  @override
  Widget build(BuildContext context) => PdfViewer.file(path);
}
