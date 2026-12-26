import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../app/theme/cloudora_theme.dart';

/// Plays a local video or audio file inside the app (libmpv via media_kit).
class MediaViewer extends StatefulWidget {
  const MediaViewer({
    required this.source,
    required this.audio,
    this.onCompleted,
    this.onProgress,
    super.key,
  });

  /// Playback position and total length, as they change.
  final void Function(Duration position, Duration total)? onProgress;

  /// A local file path or a `http://127.0.0.1` streaming URL.
  final String source;
  final bool audio;

  /// Called once when playback reaches the end.
  final VoidCallback? onCompleted;

  @override
  State<MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<MediaViewer> {
  late final Player _player = Player();
  late final VideoController _video = VideoController(_player);
  final _subs = <StreamSubscription<Object?>>[];
  String? _error;
  bool _buffering = true;

  @override
  void initState() {
    super.initState();
    _subs.add(
      _player.stream.error.listen((e) {
        if (mounted && e.isNotEmpty) setState(() => _error = e);
      }),
    );
    _subs.add(
      _player.stream.buffering.listen((b) {
        if (mounted) setState(() => _buffering = b);
      }),
    );
    _subs.add(
      _player.stream.completed.listen((done) {
        if (done) widget.onCompleted?.call();
      }),
    );
    _subs.add(
      _player.stream.position.listen(
        (pos) => widget.onProgress?.call(pos, _player.state.duration),
      ),
    );
    _player.open(Media(widget.source));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = Video(controller: _video);
    final Widget media = widget.audio
        ? Column(
            children: [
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
          )
        : video;
    return Stack(
      children: [
        Positioned.fill(child: media),
        if (_buffering && _error == null)
          const IgnorePointer(
            child: Center(child: CircularProgressIndicator()),
          ),
        if (_error != null)
          Align(
            alignment: Alignment.topCenter,
            child: Container(
              width: double.infinity,
              color: Colors.black87,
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
}

/// Shows a local PDF inside the app (PDFium via pdfrx).
class PdfPane extends StatelessWidget {
  const PdfPane({required this.path, super.key});

  final String path;

  @override
  Widget build(BuildContext context) => PdfViewer.file(path);
}
