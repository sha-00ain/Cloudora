import 'package:flutter/services.dart';

/// Keeps Android's process alive while automatic backup is on, through a
/// foreground service (scripts/android/BackupService.kt). Other platforms:
/// nothing to do here (Windows uses [DesktopBackground]).
abstract final class BackgroundKeeper {
  static const _channel = MethodChannel('cloudora/backup');

  static Future<void> androidService(bool on, String title) async {
    try {
      await _channel.invokeMethod<void>('keepAlive', {
        'on': on,
        'title': title,
      });
    } on MissingPluginException {
      // not Android
    } on PlatformException {
      // The backup still runs while the app is open.
    }
  }
}
