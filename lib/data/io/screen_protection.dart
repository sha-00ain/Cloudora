import 'package:flutter/services.dart';

/// Asks the Android window to hide the app from screenshots, screen recording
/// and the recent-apps preview (`FLAG_SECURE`). Only Cloudora's own window is
/// affected; it cannot hide anything in other apps. On platforms without the
/// native side (Windows, tests) every call quietly does nothing.
class ScreenProtection {
  const ScreenProtection({
    MethodChannel channel = const MethodChannel('cloudora/window'),
  }) : _channel = channel;

  final MethodChannel _channel;

  /// Returns true when the native side accepted the request.
  Future<bool> setSecure(bool secure) async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'setSecure',
        <String, Object?>{'secure': secure},
      );
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
