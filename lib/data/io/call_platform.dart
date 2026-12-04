import 'package:flutter/services.dart';

/// Android pieces around a call: the foreground service that keeps it alive,
/// the audio mode, the loudspeaker. (scripts/android/MainActivity.kt)
abstract interface class CallPlatform {
  Future<void> begin(String title);
  Future<void> end();
  Future<void> setSpeaker(bool on);

  /// Whether the microphone may be used (asks the first time).
  Future<bool> ensureMicrophone();
}

class MethodChannelCallPlatform implements CallPlatform {
  const MethodChannelCallPlatform({required this.microphone});

  /// Asks for / checks the microphone permission.
  final Future<bool> Function() microphone;

  static const _channel = MethodChannel('cloudora/call');

  @override
  Future<void> begin(String title) async {
    try {
      await _channel.invokeMethod<void>('requestNotifications');
      await _channel.invokeMethod<void>('begin', {'title': title});
    } on PlatformException {
      // The call still works without the service; only background survival suffers.
    } on MissingPluginException {
      // not Android
    }
  }

  @override
  Future<void> end() async {
    try {
      await _channel.invokeMethod<void>('end');
    } on PlatformException {
      // nothing to undo
    } on MissingPluginException {
      // not Android
    }
  }

  @override
  Future<void> setSpeaker(bool on) async {
    try {
      await _channel.invokeMethod<void>('setSpeaker', {'on': on});
    } on PlatformException {
      // keep the previous route
    } on MissingPluginException {
      // not Android
    }
  }

  @override
  Future<bool> ensureMicrophone() => microphone();
}
