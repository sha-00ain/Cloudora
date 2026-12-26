import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:window_manager/window_manager.dart';

/// Shows Android notifications for new messages and incoming calls while the
/// app is in the background (scripts/android/MainActivity.kt). Elsewhere, and
/// in tests, every call quietly does nothing.
abstract interface class SystemNotifier {
  Future<void> requestPermission();
  Future<void> show({
    required int id,
    required String title,
    required String body,
    bool call = false,
  });
  Future<void> cancel(int id);
}

class ChannelSystemNotifier implements SystemNotifier {
  const ChannelSystemNotifier();

  static const _channel = MethodChannel('cloudora/notify');

  Future<void> _invoke(String method, [Map<String, Object?>? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // not Android
    } on PlatformException {
      // notifications are optional
    }
  }

  @override
  Future<void> requestPermission() => _invoke('permission');

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    bool call = false,
  }) => _invoke('show', {
    'id': id,
    'title': title,
    'body': body,
    'channel': call ? 'calls' : 'messages',
  });

  @override
  Future<void> cancel(int id) => _invoke('cancel', {'id': id});
}

/// Windows toast notifications (like Telegram Desktop): they appear while the
/// window is minimised, in the tray or behind other windows; clicking one brings
/// Cloudora to the front.
class DesktopSystemNotifier implements SystemNotifier {
  DesktopSystemNotifier();

  var _ready = false;
  final _open = <int, LocalNotification>{};

  Future<void> _setup() async {
    if (_ready) return;
    await localNotifier.setup(
      appName: 'Cloudora',
      shortcutPolicy: ShortcutPolicy.requireCreate,
    );
    _ready = true;
  }

  @override
  Future<void> requestPermission() async {}

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    bool call = false,
  }) async {
    try {
      await _setup();
      await _open.remove(id)?.close();
      final n = LocalNotification(identifier: '$id', title: title, body: body);
      n.onClick = () async {
        await windowManager.show();
        await windowManager.focus();
      };
      _open[id] = n;
      await n.show();
    } on Object {
      // notifications are optional
    }
  }

  @override
  Future<void> cancel(int id) async {
    try {
      await _open.remove(id)?.close();
    } on Object {
      // already gone
    }
  }
}

/// The notifier for this platform (Android channel, Windows toasts).
SystemNotifier platformSystemNotifier() => Platform.isWindows
    ? DesktopSystemNotifier()
    : const ChannelSystemNotifier();
