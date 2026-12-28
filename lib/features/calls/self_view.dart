import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../data/io/call_engine.dart' show RemoteFrame;

/// Self-view for cameras the media engine captures itself (Windows). It asks
/// the engine for the newest picture (BGRA) about ten times a second.
class NativeSelfView extends StatefulWidget {
  const NativeSelfView({required this.fetch, super.key});

  final RemoteFrame? Function() fetch;

  @override
  State<NativeSelfView> createState() => _NativeSelfViewState();
}

class _NativeSelfViewState extends State<NativeSelfView> {
  Timer? _timer;
  ui.Image? _image;
  var _decoding = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _poll());
  }

  void _poll() {
    if (_decoding) return;
    final f = widget.fetch();
    if (f == null) return;
    _decoding = true;
    ui.decodeImageFromPixels(
      f.rgba,
      f.width,
      f.height,
      ui.PixelFormat.bgra8888,
      (image) {
        _decoding = false;
        if (!mounted) {
          image.dispose();
          return;
        }
        final old = _image;
        setState(() => _image = image);
        old?.dispose();
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) return const SizedBox.expand();
    // Mirrored, like every self-view.
    return Transform.flip(
      flipX: true,
      child: RawImage(image: image, fit: BoxFit.cover),
    );
  }
}
