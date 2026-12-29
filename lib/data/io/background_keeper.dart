import 'package:flutter/services.dart';

/// Keeps Android's process alive in the background through a foreground
/// service (scripts/android/BackupService.kt). Two things can ask for it
/// (automatic backup and "Stay connected"); the service runs while either
/// wants it. Other platforms: nothing to do here (Windows uses
/// [DesktopBackground]).
abstract final class BackgroundKeeper {
  static const _channel = MethodChannel('cloudora/backup');
  static final _holders = <String, String>{};

  /// Automatic backup.
  static Future<void> androidService(bool on, String title) =>
      hold('backup', on, title);

  /// "Stay connected": keeps messages and calls arriving while the app is
  /// in the background.
  static Future<void> connection(bool on, String title) =>
      hold('connect', on, title);

  static Future<void> hold(String who, bool on, String title) async {
    if (on) {
      _holders[who] = title;
    } else {
      _holders.remove(who);
    }
    try {
      await _channel.invokeMethod<void>('keepAlive', {
        'on': _holders.isNotEmpty,
        'title': _holders.isEmpty ? title : _holders.values.last,
      });
    } on MissingPluginException {
      // not Android
    } on PlatformException {
      // The work still runs while the app is open.
    }
  }
}
