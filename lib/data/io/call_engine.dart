import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../../domain/calls/call_models.dart';

/// What the media engine reports.
enum EngineState { starting, established, reconnecting, failed }

class CallEngineException implements Exception {
  const CallEngineException(this.message);
  final String message;
  @override
  String toString() => 'CallEngineException: $message';
}

/// One running call inside the media engine.
abstract interface class CallSession {
  Stream<EngineState> get states;

  /// Signalling bytes to send to the other side (via Telegram).
  Stream<Uint8List> get signaling;

  void receiveSignaling(Uint8List data);
  void setMuted(bool muted);
  Future<void> stop();
}

/// One decoded picture from the other side (4 bytes per pixel, R,G,B,A).
final class RemoteFrame {
  const RemoteFrame(this.width, this.height, this.rgba);
  final int width;
  final int height;
  final Uint8List rgba;
}

/// One camera picture in Android YUV_420_888 layout.
final class CameraFrame {
  const CameraFrame({
    required this.y,
    required this.u,
    required this.v,
    required this.yStride,
    required this.uStride,
    required this.vStride,
    required this.uvPixelStride,
    required this.width,
    required this.height,
    required this.rotation,
  });
  final Uint8List y;
  final Uint8List u;
  final Uint8List v;
  final int yStride;
  final int uStride;
  final int vStride;
  final int uvPixelStride;
  final int width;
  final int height;

  /// Degrees clockwise (0, 90, 180, 270) to turn the picture upright.
  final int rotation;
}

/// Extra abilities of a call session that carries video.
abstract interface class VideoCallSession implements CallSession {
  Stream<RemoteFrame> get remoteFrames;

  /// The other side's camera: 0 off, 1 paused, 2 on.
  Stream<int> get remoteVideoState;

  void setVideoEnabled(bool on);
  void pushFrame(CameraFrame frame);

  /// Windows: the engine captures the camera itself. False when no camera.
  bool grabCamera();
  void stopGrabCamera();

  /// Windows: newest self-view picture, BGRA; null when there is no new one.
  RemoteFrame? previewFrame();
}

/// The audio engine (tgcalls, a separate native library). Absent in builds
/// that were made without it; then voice calls are not offered.
abstract interface class CallEngine {
  bool get available;

  /// Local protocol, sent to Telegram when a call starts; null if unavailable.
  CallProtocolInfo? get protocol;

  /// Starts media for a call. [config] is built by [buildEngineConfig].
  Future<CallSession> start(Map<String, dynamic> config);
}

/// Engine that is not there.
class NoCallEngine implements CallEngine {
  const NoCallEngine();
  @override
  bool get available => false;
  @override
  CallProtocolInfo? get protocol => null;
  @override
  Future<CallSession> start(Map<String, dynamic> config) =>
      Future.error(const CallEngineException('no call engine'));
}

typedef _StateCbC = Void Function(Int64, Int32);
typedef _SignalCbC = Void Function(Int64, Pointer<Uint8>, Int32);
typedef _VideoCbC = Void Function(Int64, Int32, Int32, Pointer<Uint8>);
typedef _MediaCbC = Void Function(Int64, Int32, Int32);
typedef _StartC =
    Pointer<Void> Function(
      Pointer<Utf8>,
      Pointer<NativeFunction<_StateCbC>>,
      Pointer<NativeFunction<_SignalCbC>>,
      Int64,
      Pointer<Utf8>,
      Int32,
    );
typedef _StartD =
    Pointer<Void> Function(
      Pointer<Utf8>,
      Pointer<NativeFunction<_StateCbC>>,
      Pointer<NativeFunction<_SignalCbC>>,
      int,
      Pointer<Utf8>,
      int,
    );

String get _libraryName =>
    Platform.isWindows ? 'cloudora_calls.dll' : 'libcloudora_calls.so';

/// The native engine (`libcloudora_calls.so` / `cloudora_calls.dll`) over FFI.
class NativeCallEngine implements CallEngine {
  NativeCallEngine._(this._lib, this.protocol);

  final DynamicLibrary _lib;
  @override
  final CallProtocolInfo protocol;

  @override
  bool get available => true;

  /// Loads the library; null when it is not part of this build or cannot be
  /// loaded (wrong phone, missing symbol).
  static NativeCallEngine? tryLoad() {
    if (!Platform.isAndroid && !Platform.isWindows) return null;
    try {
      final lib = DynamicLibrary.open(_libraryName);
      final maxLayer = lib.lookupFunction<Int32 Function(), int Function()>(
        'cc_max_layer',
      )();
      final versions = lib
          .lookupFunction<
            Int32 Function(Pointer<Utf8>, Int32),
            int Function(Pointer<Utf8>, int)
          >('cc_versions');
      final buffer = calloc<Uint8>(256).cast<Utf8>();
      try {
        versions(buffer, 256);
        final list = buffer
            .toDartString()
            .split(',')
            .where((v) => v.isNotEmpty)
            .toList();
        if (list.isEmpty) return null;
        return NativeCallEngine._(
          lib,
          CallProtocolInfo(maxLayer: maxLayer, versions: list),
        );
      } finally {
        calloc.free(buffer);
      }
    } on Object {
      return null;
    }
  }

  @override
  Future<CallSession> start(Map<String, dynamic> config) async {
    final start = _lib.lookupFunction<_StartC, _StartD>('cc_start');
    final states = StreamController<EngineState>.broadcast();
    final outgoing = StreamController<Uint8List>.broadcast();
    final free = _lib
        .lookup<NativeFunction<Void Function(Pointer<Void>)>>('cc_free')
        .asFunction<void Function(Pointer<Void>)>();

    final stateCb = NativeCallable<_StateCbC>.listener((int user, int state) {
      if (states.isClosed) return;
      states.add(switch (state) {
        2 => EngineState.established,
        3 => EngineState.failed,
        4 => EngineState.reconnecting,
        _ => EngineState.starting,
      });
    });
    final signalCb = NativeCallable<_SignalCbC>.listener((
      int user,
      Pointer<Uint8> data,
      int length,
    ) {
      // The native side handed over a malloc'd copy: take the bytes, free it.
      final bytes = Uint8List.fromList(data.asTypedList(length));
      free(data.cast<Void>());
      if (!outgoing.isClosed) outgoing.add(bytes);
    });

    final json = jsonEncode(config).toNativeUtf8();
    final error = calloc<Uint8>(256).cast<Utf8>();
    try {
      final handle = start(
        json,
        stateCb.nativeFunction,
        signalCb.nativeFunction,
        0,
        error,
        256,
      );
      if (handle == nullptr) {
        final message = error.toDartString();
        stateCb.close();
        signalCb.close();
        await states.close();
        await outgoing.close();
        throw CallEngineException(message.isEmpty ? 'start failed' : message);
      }
      final session = _NativeSession(
        _lib,
        handle,
        states,
        outgoing,
        stateCb,
        signalCb,
      );
      session._initVideo(free);
      return session;
    } finally {
      calloc.free(json);
      calloc.free(error);
    }
  }
}

class _NativeSession implements VideoCallSession {
  _NativeSession(
    this._lib,
    this._handle,
    this._states,
    this._outgoing,
    this._stateCb,
    this._signalCb,
  );

  final DynamicLibrary _lib;
  final Pointer<Void> _handle;
  final StreamController<EngineState> _states;
  final StreamController<Uint8List> _outgoing;
  final NativeCallable<_StateCbC> _stateCb;
  final NativeCallable<_SignalCbC> _signalCb;
  bool _stopped = false;
  final _frames = StreamController<RemoteFrame>.broadcast();
  final _remoteState = StreamController<int>.broadcast();
  NativeCallable<_VideoCbC>? _videoCb;
  NativeCallable<_MediaCbC>? _mediaCb;

  @override
  Stream<RemoteFrame> get remoteFrames => _frames.stream;

  @override
  Stream<int> get remoteVideoState => _remoteState.stream;

  /// Hooks the video callbacks. Engines built without video lack the symbol;
  /// calls then stay audio only.
  void _initVideo(void Function(Pointer<Void>) free) {
    try {
      final set = _lib
          .lookupFunction<
            Void Function(
              Pointer<Void>,
              Pointer<NativeFunction<_VideoCbC>>,
              Pointer<NativeFunction<_MediaCbC>>,
            ),
            void Function(
              Pointer<Void>,
              Pointer<NativeFunction<_VideoCbC>>,
              Pointer<NativeFunction<_MediaCbC>>,
            )
          >('cc_set_video_callbacks');
      final video = NativeCallable<_VideoCbC>.listener((
        int user,
        int w,
        int h,
        Pointer<Uint8> rgba,
      ) {
        final bytes = Uint8List.fromList(rgba.asTypedList(w * h * 4));
        free(rgba.cast<Void>());
        if (!_frames.isClosed) _frames.add(RemoteFrame(w, h, bytes));
      });
      final media = NativeCallable<_MediaCbC>.listener((
        int user,
        int audio,
        int videoState,
      ) {
        if (!_remoteState.isClosed) _remoteState.add(videoState);
      });
      _videoCb = video;
      _mediaCb = media;
      set(_handle, video.nativeFunction, media.nativeFunction);
    } on Object {
      // No video in this engine build.
    }
  }

  @override
  void setVideoEnabled(bool on) {
    if (_stopped) return;
    try {
      _lib.lookupFunction<
        Void Function(Pointer<Void>, Int32),
        void Function(Pointer<Void>, int)
      >('cc_video_enable')(_handle, on ? 1 : 0);
    } on Object {
      // No video in this engine build.
    }
  }

  @override
  bool grabCamera() {
    if (_stopped || !Platform.isWindows) return false;
    try {
      return _lib.lookupFunction<
            Int32 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('cc_video_grab_start')(_handle) !=
          0;
    } on Object {
      return false;
    }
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
          >('cc_video_preview')(_handle, buffer, capacity, w, h);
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
    try {
      _lib.lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('cc_video_grab_stop')(_handle);
    } on Object {
      // Not in this build.
    }
  }

  @override
  void pushFrame(CameraFrame f) {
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
      >('cc_video_push')(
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
  Stream<EngineState> get states => _states.stream;

  @override
  Stream<Uint8List> get signaling => _outgoing.stream;

  @override
  void receiveSignaling(Uint8List data) {
    if (_stopped || data.isEmpty) return;
    final fn = _lib
        .lookupFunction<
          Void Function(Pointer<Void>, Pointer<Uint8>, Int32),
          void Function(Pointer<Void>, Pointer<Uint8>, int)
        >('cc_signal_in');
    final buffer = calloc<Uint8>(data.length);
    try {
      buffer.asTypedList(data.length).setAll(0, data);
      fn(_handle, buffer, data.length);
    } finally {
      calloc.free(buffer);
    }
  }

  @override
  void setMuted(bool muted) {
    if (_stopped) return;
    _lib.lookupFunction<
      Void Function(Pointer<Void>, Int32),
      void Function(Pointer<Void>, int)
    >('cc_set_mute')(_handle, muted ? 1 : 0);
  }

  @override
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    final address = _handle.address;
    // Stopping waits for the engine's threads: keep it off the UI isolate.
    await Isolate.run(() {
      final lib = DynamicLibrary.open(_libraryName);
      lib.lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('cc_stop')(Pointer<Void>.fromAddress(address));
    });
    _stateCb.close();
    _signalCb.close();
    _videoCb?.close();
    _mediaCb?.close();
    await _frames.close();
    await _remoteState.close();
    await _states.close();
    await _outgoing.close();
  }
}
