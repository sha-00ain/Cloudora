import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// A recorded voice note.
typedef VoiceClip = ({String path, int seconds});

/// Records short voice notes. Only Android can write the Ogg Opus format
/// Telegram expects, so other platforms have no recorder.
abstract interface class VoiceRecorder {
  /// False when the microphone permission or the Opus encoder is missing.
  Future<bool> start();

  /// Ends the recording; null when nothing usable was recorded.
  Future<VoiceClip?> stop();

  /// Throws the recording away.
  Future<void> cancel();

  Future<void> dispose();
}

class PlatformVoiceRecorder implements VoiceRecorder {
  PlatformVoiceRecorder() : _rec = AudioRecorder();

  final AudioRecorder _rec;
  final _clock = Stopwatch();
  String? _path;

  @override
  Future<bool> start() async {
    try {
      if (!await _rec.hasPermission()) return false;
      if (!await _rec.isEncoderSupported(AudioEncoder.opus)) return false;
      final dir = await getTemporaryDirectory();
      final path = p.join(
        dir.path,
        'voice_${DateTime.now().millisecondsSinceEpoch}.ogg',
      );
      await _rec.start(
        const RecordConfig(encoder: AudioEncoder.opus, numChannels: 1),
        path: path,
      );
      _path = path;
      _clock
        ..reset()
        ..start();
      return true;
    } on Object {
      return false;
    }
  }

  @override
  Future<VoiceClip?> stop() async {
    _clock.stop();
    final seconds = _clock.elapsed.inSeconds;
    try {
      final path = await _rec.stop() ?? _path;
      _path = null;
      if (path == null) return null;
      if (seconds < 1) {
        await _delete(path);
        return null;
      }
      return (path: path, seconds: seconds);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> cancel() async {
    _clock.stop();
    final path = _path;
    _path = null;
    try {
      await _rec.cancel();
    } on Object {
      // Nothing was recording.
    }
    if (path != null) await _delete(path);
  }

  @override
  Future<void> dispose() async {
    try {
      await _rec.dispose();
    } on Object {
      // Already released.
    }
  }

  static Future<void> _delete(String path) async {
    try {
      await File(path).delete();
    } on Object {
      // Best effort: it is only a cache file.
    }
  }
}
