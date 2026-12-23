import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Makes a small still picture of a local video (one frame, via libmpv), so
/// videos show a real thumbnail in the gallery on Android and Windows.
///
/// One picture is made at a time and kept on disk (so each video is decoded
/// once, ever); the player is disposed right after, which keeps memory low.
/// Off by default so widget tests never start a native player: `main.dart`
/// turns it on.
class VideoThumbnailer {
  VideoThumbnailer._();

  static final VideoThumbnailer instance = VideoThumbnailer._();

  /// Set by `main.dart` once MediaKit is initialised.
  static bool enabled = false;

  final _done = <String, Future<String?>>{};
  final _waiting = Queue<Completer<void>>();
  var _busy = false;
  Directory? _dir;

  /// Path of a JPEG thumbnail of [video], or null when none could be made.
  Future<String?> thumbFor(String video, DateTime modified, int size) {
    if (!enabled) return Future<String?>.value();
    final key = '$video|${modified.millisecondsSinceEpoch}|$size';
    return _done.putIfAbsent(key, () => _make(video, key, size));
  }

  Future<String?> _make(String video, String key, int size) async {
    try {
      final dir = _dir ??= Directory(
        p.join((await getTemporaryDirectory()).path, 'video_thumbs'),
      );
      await dir.create(recursive: true);
      final out = File(p.join(dir.path, '${sha1.convert(key.codeUnits)}.jpg'));
      if (await out.exists() && await out.length() > 0) return out.path;
      await _acquire();
      try {
        final bytes = await _grab(video, size);
        if (bytes == null || bytes.isEmpty) return null;
        await out.writeAsBytes(bytes, flush: true);
        return out.path;
      } finally {
        _release();
      }
    } on Object {
      return null;
    }
  }

  Future<List<int>?> _grab(String video, int size) async {
    final player = Player();
    try {
      final controller = VideoController(
        player,
        configuration: VideoControllerConfiguration(
          width: size,
          height: size,
          enableHardwareAcceleration: false,
        ),
      );
      await player.setVolume(0);
      await player.open(Media(video), play: false);
      await controller.waitUntilFirstFrameRendered.timeout(
        const Duration(seconds: 10),
      );
      // Skip a possible black first frame.
      await player.seek(const Duration(seconds: 1));
      await Future<void>.delayed(const Duration(milliseconds: 350));
      return await player.screenshot(format: 'image/jpeg');
    } on Object {
      return null;
    } finally {
      await player.dispose();
    }
  }

  Future<void> _acquire() {
    if (!_busy) {
      _busy = true;
      return Future<void>.value();
    }
    final c = Completer<void>();
    _waiting.add(c);
    return c.future;
  }

  void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeFirst().complete();
    } else {
      _busy = false;
    }
  }
}
