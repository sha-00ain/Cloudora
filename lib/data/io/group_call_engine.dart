import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'call_engine.dart' show CameraFrame, RemoteFrame;

/// What the group engine reports about one voice: its level and whether the
/// person is speaking (matched to a participant by [ssrc]).
final class GroupLevel {
  const GroupLevel(this.ssrc, this.level, this.speaking);
  final int ssrc;
  final double level;
  final bool speaking;
}

/// The data Telegram needs to let this device into a voice chat.
final class GroupJoinPayload {
  const GroupJoinPayload(this.audioSsrc, this.json);
  final int audioSsrc;
  final String json;
}

/// What a session is for: voice only, voice + camera, or screen sharing.
/// [screenAudio]: a screen share that also carries the computer's sound (Windows).
enum GroupMode { audio, video, screen, screenAudio }

/// A decoded picture of one participant's video ([endpoint] from Telegram).
final class GroupFrame {
  const GroupFrame(this.endpoint, this.frame);
  final String endpoint;
  final RemoteFrame frame;
}

/// A remote video stream the engine should receive (from Telegram's
/// participant `video_info` / `screen_sharing_video_info`).
final class GroupVideoChannel {
  const GroupVideoChannel({
    required this.endpoint,
    required this.audioSsrc,
    required this.groups,
    this.quality = 1,
  });
  final String endpoint;
  final int audioSsrc;

  /// 0 thumbnail, 1 medium, 2 full.
  final int quality;
  final List<({String semantics, List<int> ssrcs})> groups;

  Map<String, Object> toJson() => {
    'endpoint': endpoint,
    'audio': audioSsrc,
    'quality': quality,
    'groups': [
      for (final g in groups) {'semantics': g.semantics, 'ssrcs': g.ssrcs},
    ],
  };
}

/// A top-level window that can be shared (Windows).
class ShareWindow {
  const ShareWindow(this.id, this.title);
  final int id;
  final String title;
}

/// One running voice chat inside the media engine.
abstract interface class GroupSession {
  Stream<bool> get connected;
  Stream<GroupLevel> get levels;

  /// Decoded video of other participants (video mode only).
  Stream<GroupFrame> get frames;

  /// Camera on/off. Switch on before [emitJoin] so the payload announces video.
  void setCameraEnabled(bool on);
  void pushCamera(CameraFrame frame);

  /// Screen sharing session: one 32-bit frame (bgra: bytes B,G,R,A).
  void pushScreen(
    Uint8List data,
    int stride,
    int width,
    int height, {
    bool bgra = false,
  });

  /// Windows: let the engine grab the main monitor itself. False elsewhere.
  bool grabScreen({int window = 0});

  /// Windows: the engine captures the camera itself. False when no camera.
  bool grabCamera();
  void stopGrabCamera();

  /// Windows: newest self-view picture, BGRA; null when there is no new one.
  RemoteFrame? previewFrame();

  /// The remote video streams to receive (replaces the previous list).
  void setVideoChannels(List<GroupVideoChannel> channels);

  /// Creates the join payload (sent to Telegram's `joinVideoChat`).
  Future<GroupJoinPayload> emitJoin();

  /// Telegram's answer to the join.
  void setJoinResponse(String json);

  void setMuted(bool muted);
  void removeSsrc(int ssrc);
  void setVolume(int ssrc, double volume);
  Future<void> stop();
}

/// The group engine (tgcalls group instance). Absent in builds made without
/// the native library; then voice chats are not offered.
abstract interface class GroupCallEngine {
  bool get available;
  Future<GroupSession> start({GroupMode mode = GroupMode.video});

  /// Windows: windows that can be shared instead of the whole screen.
  List<ShareWindow> shareWindows();
}

class NoGroupCallEngine implements GroupCallEngine {
  const NoGroupCallEngine();
  @override
  bool get available => false;
  @override
  Future<GroupSession> start({GroupMode mode = GroupMode.video}) =>
      Future.error(StateError('no group call engine'));
  @override
  List<ShareWindow> shareWindows() => const [];
}

typedef _StateCbC = Void Function(Int64, Int32);
typedef _LevelCbC = Void Function(Int64, Uint32, Float, Int32);
typedef _JoinCbC = Void Function(Int64, Uint32, Pointer<Uint8>, Int32);
typedef _FrameCbC =
    Void Function(Int64, Pointer<Utf8>, Int32, Int32, Pointer<Uint8>);
typedef _StartC =
    Pointer<Void> Function(
      Pointer<NativeFunction<_StateCbC>>,
      Pointer<NativeFunction<_LevelCbC>>,
      Int64,
      Int32,
      Pointer<Utf8>,
      Int32,
    );
typedef _StartD =
    Pointer<Void> Function(
      Pointer<NativeFunction<_StateCbC>>,
      Pointer<NativeFunction<_LevelCbC>>,
      int,
      int,
      Pointer<Utf8>,
      int,
    );

String get _libraryName =>
    Platform.isWindows ? 'cloudora_calls.dll' : 'libcloudora_calls.so';

/// `cloudora_calls` over FFI (same library as the one-to-one calls).
class NativeGroupCallEngine implements GroupCallEngine {
  NativeGroupCallEngine._(this._lib);

  final DynamicLibrary _lib;

  @override
  bool get available => true;

  /// Null when the library is missing or built without the group functions.
  static NativeGroupCallEngine? tryLoad() {
    if (!Platform.isAndroid && !Platform.isWindows) return null;
    try {
      final lib = DynamicLibrary.open(_libraryName);
      lib.lookup<NativeFunction<Void Function()>>('cg_start');
      return NativeGroupCallEngine._(lib);
    } on Object {
      return null;
    }
  }

  @override
  List<ShareWindow> shareWindows() {
    if (!Platform.isWindows) return const [];
    const capacity = 64 * 1024;
    final buffer = calloc<Uint8>(capacity);
    try {
      final n = _lib
          .lookupFunction<
            Int32 Function(Pointer<Uint8>, Int32),
            int Function(Pointer<Uint8>, int)
          >('cg_window_list')(buffer, capacity);
      if (n <= 0) return const [];
      final list = jsonDecode(
        utf8.decode(buffer.asTypedList(n), allowMalformed: true),
      );
      return [
        if (list is List)
          for (final w in list)
            if (w is Map && w['id'] is int && w['title'] is String)
              ShareWindow(w['id'] as int, w['title'] as String),
      ];
    } on Object {
      return const [];
    } finally {
      calloc.free(buffer);
    }
  }

  @override
  Future<GroupSession> start({GroupMode mode = GroupMode.video}) async {
    final start = _lib.lookupFunction<_StartC, _StartD>('cg_start');
    final connected = StreamController<bool>.broadcast();
    final levels = StreamController<GroupLevel>.broadcast();
    final stateCb = NativeCallable<_StateCbC>.listener((int user, int state) {
      if (!connected.isClosed) connected.add(state != 0);
    });
    final levelCb = NativeCallable<_LevelCbC>.listener((
      int user,
      int ssrc,
      double level,
      int speaking,
    ) {
      if (!levels.isClosed) levels.add(GroupLevel(ssrc, level, speaking != 0));
    });
    final frames = StreamController<GroupFrame>.broadcast();
    final free = _lib
        .lookup<NativeFunction<Void Function(Pointer<Void>)>>('cc_free')
        .asFunction<void Function(Pointer<Void>)>();
    final frameCb = NativeCallable<_FrameCbC>.listener((
      int user,
      Pointer<Utf8> endpoint,
      int w,
      int h,
      Pointer<Uint8> rgba,
    ) {
      // `endpoint` is only valid during the native call, but listener
      // callables run later: the engine therefore copies it (see cg_frame).
      final name = endpoint.toDartString();
      final bytes = Uint8List.fromList(rgba.asTypedList(w * h * 4));
      free(rgba.cast<Void>());
      free(endpoint.cast<Void>());
      if (!frames.isClosed) {
        frames.add(GroupFrame(name, RemoteFrame(w, h, bytes)));
      }
    });
    final error = calloc<Uint8>(256).cast<Utf8>();
    try {
      final handle = start(
        stateCb.nativeFunction,
        levelCb.nativeFunction,
        0,
        switch (mode) {
          GroupMode.audio => 0,
          GroupMode.video => 1,
          GroupMode.screen => 2,
          GroupMode.screenAudio => 3,
        },
        error,
        256,
      );
      if (handle == nullptr) {
        final message = error.toDartString();
        stateCb.close();
        levelCb.close();
        frameCb.close();
        await connected.close();
        await levels.close();
        await frames.close();
        throw StateError(message.isEmpty ? 'start failed' : message);
      }
      _lib.lookupFunction<
        Void Function(Pointer<Void>, Pointer<NativeFunction<_FrameCbC>>),
        void Function(Pointer<Void>, Pointer<NativeFunction<_FrameCbC>>)
      >('cg_set_frame_callback')(handle, frameCb.nativeFunction);
      return _NativeGroupSession(
        _lib,
        handle,
        connected,
        levels,
        frames,
        stateCb,
        levelCb,
        frameCb,
      );
    } finally {
      calloc.free(error);
    }
  }
}

class _NativeGroupSession implements GroupSession {
  _NativeGroupSession(
    this._lib,
    this._handle,
    this._connected,
    this._levels,
    this._frames,
    this._stateCb,
    this._levelCb,
    this._frameCb,
  );

  final DynamicLibrary _lib;
  final Pointer<Void> _handle;
  final StreamController<bool> _connected;
  final StreamController<GroupLevel> _levels;
  final NativeCallable<_StateCbC> _stateCb;
  final NativeCallable<_LevelCbC> _levelCb;
  final StreamController<GroupFrame> _frames;
  final NativeCallable<_FrameCbC> _frameCb;
  bool _stopped = false;

  @override
  Stream<GroupFrame> get frames => _frames.stream;

  @override
  void setCameraEnabled(bool on) {
    if (_stopped) return;
    _lib.lookupFunction<
      Void Function(Pointer<Void>, Int32),
      void Function(Pointer<Void>, int)
    >('cg_camera_enable')(_handle, on ? 1 : 0);
  }

  @override
  void pushCamera(CameraFrame f) {
    if (_stopped) return;
    final y = calloc<Uint8>(f.y.length);
    final u = calloc<Uint8>(f.u.length);
    final v = calloc<Uint8>(f.v.length);
    try {
      y.asTypedList(f.y.length).setAll(0, f.y);
      u.asTypedList(f.u.length).setAll(0, f.u);
      v.asTypedList(f.v.length).setAll(0, f.v);
      _lib.lookupFunction<
        Void Function(
          Pointer<Void>,
          Pointer<Uint8>,
          Int32,
          Pointer<Uint8>,
          Int32,
          Pointer<Uint8>,
          Int32,
          Int32,
          Int32,
          Int32,
          Int32,
        ),
        void Function(
          Pointer<Void>,
          Pointer<Uint8>,
          int,
          Pointer<Uint8>,
          int,
          Pointer<Uint8>,
          int,
          int,
          int,
          int,
          int,
        )
      >('cg_camera_push')(
        _handle,
        y,
        f.yStride,
        u,
        f.uStride,
        v,
        f.vStride,
        f.uvPixelStride,
        f.width,
        f.height,
        f.rotation,
      );
    } on Object {
      // A dropped frame is harmless.
    } finally {
      calloc.free(y);
      calloc.free(u);
      calloc.free(v);
    }
  }

  @override
  void pushScreen(
    Uint8List data,
    int stride,
    int width,
    int height, {
    bool bgra = false,
  }) {
    if (_stopped) return;
    final buffer = calloc<Uint8>(data.length);
    try {
      buffer.asTypedList(data.length).setAll(0, data);
      _lib.lookupFunction<
        Void Function(
          Pointer<Void>,
          Pointer<Uint8>,
          Int32,
          Int32,
          Int32,
          Int32,
        ),
        void Function(Pointer<Void>, Pointer<Uint8>, int, int, int, int)
      >('cg_screen_push')(_handle, buffer, stride, width, height, bgra ? 0 : 1);
    } on Object {
      // Dropped frame.
    } finally {
      calloc.free(buffer);
    }
  }

  @override
  bool grabScreen({int window = 0}) {
    if (_stopped || !Platform.isWindows) return false;
    return _lib.lookupFunction<
          Int32 Function(Pointer<Void>, Int64),
          int Function(Pointer<Void>, int)
        >('cg_screen_grab_start')(_handle, window) !=
        0;
  }

  @override
  bool grabCamera() {
    if (_stopped || !Platform.isWindows) return false;
    return _lib.lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('cg_camera_grab_start')(_handle) !=
        0;
  }

  @override
  RemoteFrame? previewFrame() {
    if (_stopped || !Platform.isWindows) return null;
    const capacity = 320 * 240 * 4 * 2;
    final buffer = calloc<Uint8>(capacity);
    final w = calloc<Int32>();
    final h = calloc<Int32>();
    try {
      final ok = _lib
          .lookupFunction<
            Int32 Function(
              Pointer<Void>,
              Pointer<Uint8>,
              Int32,
              Pointer<Int32>,
              Pointer<Int32>,
            ),
            int Function(
              Pointer<Void>,
              Pointer<Uint8>,
              int,
              Pointer<Int32>,
              Pointer<Int32>,
            )
          >('cg_camera_preview')(_handle, buffer, capacity, w, h);
      if (ok == 0 || w.value <= 0 || h.value <= 0) return null;
      return RemoteFrame(
        w.value,
        h.value,
        Uint8List.fromList(buffer.asTypedList(w.value * h.value * 4)),
      );
    } on Object {
      return null;
    } finally {
      calloc.free(buffer);
      calloc.free(w);
      calloc.free(h);
    }
  }

  @override
  void stopGrabCamera() {
    if (_stopped || !Platform.isWindows) return;
    _lib.lookupFunction<
      Void Function(Pointer<Void>),
      void Function(Pointer<Void>)
    >('cg_camera_grab_stop')(_handle);
  }

  @override
  void setVideoChannels(List<GroupVideoChannel> channels) {
    if (_stopped) return;
    final text = jsonEncode([
      for (final c in channels) c.toJson(),
    ]).toNativeUtf8();
    try {
      _lib.lookupFunction<
        Void Function(Pointer<Void>, Pointer<Utf8>),
        void Function(Pointer<Void>, Pointer<Utf8>)
      >('cg_set_video_channels')(_handle, text);
    } finally {
      calloc.free(text);
    }
  }

  @override
  Stream<bool> get connected => _connected.stream;

  @override
  Stream<GroupLevel> get levels => _levels.stream;

  @override
  Future<GroupJoinPayload> emitJoin() {
    final done = Completer<GroupJoinPayload>();
    final free = _lib
        .lookup<NativeFunction<Void Function(Pointer<Void>)>>('cc_free')
        .asFunction<void Function(Pointer<Void>)>();
    late NativeCallable<_JoinCbC> joinCb;
    joinCb = NativeCallable<_JoinCbC>.listener((
      int user,
      int ssrc,
      Pointer<Uint8> json,
      int length,
    ) {
      final text = utf8.decode(json.asTypedList(length), allowMalformed: true);
      free(json.cast<Void>());
      if (!done.isCompleted) done.complete(GroupJoinPayload(ssrc, text));
      joinCb.close();
    });
    _lib.lookupFunction<
      Void Function(Pointer<Void>, Pointer<NativeFunction<_JoinCbC>>),
      void Function(Pointer<Void>, Pointer<NativeFunction<_JoinCbC>>)
    >('cg_emit_join')(_handle, joinCb.nativeFunction);
    return done.future.timeout(const Duration(seconds: 15));
  }

  @override
  void setJoinResponse(String json) {
    if (_stopped) return;
    final text = json.toNativeUtf8();
    try {
      _lib.lookupFunction<
        Void Function(Pointer<Void>, Pointer<Utf8>),
        void Function(Pointer<Void>, Pointer<Utf8>)
      >('cg_set_join_response')(_handle, text);
    } finally {
      calloc.free(text);
    }
  }

  @override
  void setMuted(bool muted) {
    if (_stopped) return;
    _lib.lookupFunction<
      Void Function(Pointer<Void>, Int32),
      void Function(Pointer<Void>, int)
    >('cg_set_muted')(_handle, muted ? 1 : 0);
  }

  @override
  void removeSsrc(int ssrc) {
    if (_stopped) return;
    _lib.lookupFunction<
      Void Function(Pointer<Void>, Uint32),
      void Function(Pointer<Void>, int)
    >('cg_remove_ssrc')(_handle, ssrc);
  }

  @override
  void setVolume(int ssrc, double volume) {
    if (_stopped) return;
    _lib.lookupFunction<
      Void Function(Pointer<Void>, Uint32, Double),
      void Function(Pointer<Void>, int, double)
    >('cg_set_volume')(_handle, ssrc, volume);
  }

  @override
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    final address = _handle.address;
    final name = _libraryName;
    await Isolate.run(() {
      final lib = DynamicLibrary.open(name);
      lib.lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('cg_stop')(Pointer<Void>.fromAddress(address));
    });
    _stateCb.close();
    _levelCb.close();
    _frameCb.close();
    await _connected.close();
    await _levels.close();
    await _frames.close();
  }
}
