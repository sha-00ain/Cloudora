import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// One picture of the screen: 32-bit, bytes R,G,B,A.
final class ScreenFrame {
  const ScreenFrame(this.rgba, this.width, this.height, this.stride);
  final Uint8List rgba;
  final int width;
  final int height;
  final int stride;
}

/// Where screen-sharing pictures come from.
abstract interface class ScreenCapture {
  /// This platform can share its screen.
  bool get supported;

  /// The media engine grabs the screen itself (Windows); [onFrame] is unused.
  bool get native;

  /// Called when the system or the user ends the capture from outside the app.
  set onEnded(void Function()? callback);

  /// Starts. Returns false when the user refuses or it is not possible.
  Future<bool> start(void Function(ScreenFrame frame) onFrame);

  Future<void> stop();
}

class NoScreenCapture implements ScreenCapture {
  const NoScreenCapture();
  @override
  set onEnded(void Function()? callback) {}
  @override
  bool get supported => false;
  @override
  bool get native => false;
  @override
  Future<bool> start(void Function(ScreenFrame frame) onFrame) async => false;
  @override
  Future<void> stop() async {}
}

/// Windows: the engine grabs the primary monitor itself.
class WindowsScreenCapture implements ScreenCapture {
  const WindowsScreenCapture();
  @override
  set onEnded(void Function()? callback) {}
  @override
  bool get supported => true;
  @override
  bool get native => true;
  @override
  Future<bool> start(void Function(ScreenFrame frame) onFrame) async => true;
  @override
  Future<void> stop() async {}
}

/// Android: MediaProjection through `scripts/android/ScreenShare.kt`. The
/// system asks the user for permission, a foreground notification shows while
/// the screen is shared, and frames (<= 720 px wide, ~8 per second) are sent
/// here over the channel.
class AndroidScreenCapture implements ScreenCapture {
  AndroidScreenCapture() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stopped') {
        onEnded?.call();
        return null;
      }
      if (call.method != 'frame') return null;
      final a = call.arguments;
      if (a is! Map) return null;
      final bytes = a['bytes'];
      final w = a['width'];
      final h = a['height'];
      final stride = a['stride'];
      if (bytes is Uint8List && w is int && h is int && stride is int) {
        _onFrame?.call(ScreenFrame(bytes, w, h, stride));
      }
      return null;
    });
  }

  static const _channel = MethodChannel('cloudora/screen');
  void Function(ScreenFrame)? _onFrame;

  @override
  void Function()? onEnded;

  @override
  bool get supported => Platform.isAndroid;

  @override
  bool get native => false;

  @override
  Future<bool> start(void Function(ScreenFrame frame) onFrame) async {
    _onFrame = onFrame;
    try {
      return await _channel.invokeMethod<bool>('start') ?? false;
    } on Object {
      _onFrame = null;
      return false;
    }
  }

  @override
  Future<void> stop() async {
    _onFrame = null;
    try {
      await _channel.invokeMethod<void>('stop');
    } on Object {
      // Already stopped.
    }
  }
}

ScreenCapture defaultScreenCapture() {
  if (Platform.isWindows) return const WindowsScreenCapture();
  if (Platform.isAndroid) return AndroidScreenCapture();
  return const NoScreenCapture();
}
