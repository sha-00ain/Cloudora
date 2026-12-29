import 'dart:io';

import 'package:flutter/services.dart';

/// One launcher icon the person can pick (Android only).
final class AppIconChoice {
  const AppIconChoice(this.id, this.top, this.bottom, {this.star = false});

  /// Matches the `Icon<Name>` activity-alias declared at build time.
  final String id;
  final int top;
  final int bottom;

  /// Drawn with a star badge, like Telegram's Premium icons (Cloudora's own art).
  final bool star;
}

/// The icons offered; the first is the normal one.
const appIconChoices = <AppIconChoice>[
  AppIconChoice('default', 0xFF0B7A75, 0xFF2646A0),
  AppIconChoice('aurora', 0xFF10B981, 0xFF6366F1),
  AppIconChoice('midnight', 0xFF111827, 0xFF1E293B),
  AppIconChoice('sunset', 0xFFFB923C, 0xFFEC4899),
  AppIconChoice('mono', 0xFFF5F5F5, 0xFFE2E8F0),
  AppIconChoice('neon', 0xFF030712, 0xFF082F49),
  AppIconChoice('gold', 0xFF78350F, 0xFFCA8A04, star: true),
  AppIconChoice('plus', 0xFF7C3AED, 0xFFDB2777, star: true),
  AppIconChoice('forest', 0xFF14532D, 0xFF166534),
];

/// Switches the launcher icon by enabling one activity-alias. Does nothing on
/// platforms without the native side (Windows, tests).
class AppIconService {
  const AppIconService({
    MethodChannel channel = const MethodChannel('cloudora/icon'),
  }) : _channel = channel;

  final MethodChannel _channel;

  bool get supported => Platform.isAndroid;

  Future<String> current() async {
    try {
      return await _channel.invokeMethod<String>('get') ?? 'default';
    } on MissingPluginException {
      return 'default';
    } on PlatformException {
      return 'default';
    }
  }

  Future<bool> set(String id) async {
    try {
      return await _channel.invokeMethod<bool>('set', <String, Object?>{
            'name': id,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
