import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';

import 'call_engine.dart';

/// Gives a video call its camera pictures.
abstract interface class CameraFeeder {
  /// Whether this platform can send camera video (Android, Windows).
  bool get supported;

  /// True when the media engine captures the camera itself (Windows, through
  /// Media Foundation); [start] is then not used and there is no self-view.
  bool get native;

  /// Opens the camera; every picture goes to [onFrame]. False when refused.
  Future<bool> start(
    void Function(CameraFrame frame) onFrame, {
    bool front = true,
  });

  /// Switches between the front and the back camera.
  Future<bool> flip();

  Future<void> stop();

  /// The self-view, or null while the camera is off.
  Widget? preview();
}

/// [CameraFeeder] over the `camera` plugin.
class PluginCameraFeeder implements CameraFeeder {
  CameraController? _controller;
  void Function(CameraFrame)? _onFrame;
  var _front = true;
  var _last = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  bool get supported => Platform.isAndroid || Platform.isWindows;

  @override
  bool get native => Platform.isWindows;

  @override
  Future<bool> start(
    void Function(CameraFrame frame) onFrame, {
    bool front = true,
  }) async {
    if (!supported || native) return false;
    await stop();
    _onFrame = onFrame;
    _front = front;
    try {
      final all = await availableCameras();
      if (all.isEmpty) return false;
      final want = front ? CameraLensDirection.front : CameraLensDirection.back;
      final desc = all.firstWhere(
        (c) => c.lensDirection == want,
        orElse: () => all.first,
      );
      final ctl = CameraController(
        desc,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await ctl.initialize();
      _controller = ctl;
      final rotation = desc.lensDirection == CameraLensDirection.front
          ? (360 - desc.sensorOrientation) % 360
          : desc.sensorOrientation;
      await ctl.startImageStream((image) {
        final now = DateTime.now();
        if (now.difference(_last) < const Duration(milliseconds: 60)) return;
        _last = now;
        if (image.planes.length < 3) return;
        final p = image.planes;
        _onFrame?.call(
          CameraFrame(
            y: p[0].bytes,
            u: p[1].bytes,
            v: p[2].bytes,
            yStride: p[0].bytesPerRow,
            uStride: p[1].bytesPerRow,
            vStride: p[2].bytesPerRow,
            uvPixelStride: p[1].bytesPerPixel ?? 1,
            width: image.width,
            height: image.height,
            rotation: rotation,
          ),
        );
      });
      return true;
    } on Object {
      await stop();
      return false;
    }
  }

  @override
  Future<bool> flip() async {
    final cb = _onFrame;
    if (cb == null) return false;
    return start(cb, front: !_front);
  }

  @override
  Future<void> stop() async {
    final c = _controller;
    _controller = null;
    if (c == null) return;
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
    } on Object {
      // already stopped
    }
    await c.dispose();
  }

  @override
  Widget? preview() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return null;
    return CameraPreview(c);
  }
}
