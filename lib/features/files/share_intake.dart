import 'dart:async';

import 'package:flutter/services.dart';

/// Files other apps send to Cloudora through the Android share sheet.
abstract interface class ShareIntake {
  /// Local paths of files shared while the app is running.
  Stream<List<String>> get incoming;

  /// Files that started the app (taken once).
  Future<List<String>> takeInitial();
}

/// Talks to `MainActivity` (added by scripts/ci/generate_platforms.sh) over
/// the `cloudora/share` channel. Android copies each shared item into the
/// app's cache folder first, so the paths here are plain local files.
class MethodChannelShareIntake implements ShareIntake {
  MethodChannelShareIntake() {
    _channel.setMethodCallHandler(_onCall);
  }

  static const _channel = MethodChannel('cloudora/share');
  final _controller = StreamController<List<String>>.broadcast();

  Future<Object?> _onCall(MethodCall call) async {
    if (call.method == 'shared') {
      final raw = call.arguments;
      if (raw is List) {
        final paths = raw.whereType<String>().toList(growable: false);
        if (paths.isNotEmpty) _controller.add(paths);
      }
    }
    return null;
  }

  @override
  Stream<List<String>> get incoming => _controller.stream;

  @override
  Future<List<String>> takeInitial() async {
    try {
      final r = await _channel.invokeMethod<List<Object?>>('takeInitial');
      return r?.whereType<String>().toList(growable: false) ?? const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }
}
