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

const _libraryName = 'libcloudora_calls.so';

/// The Android engine: `libcloudora_calls.so` over FFI.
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
    if (!Platform.isAndroid) return null;
    try {
      final lib = DynamicLibrary.open(_libraryName);
      final maxLayer = lib
          .lookupFunction<Int32 Function(), int Function()>('cc_max_layer')();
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
      return _NativeSession(
        _lib,
        handle,
        states,
        outgoing,
        stateCb,
        signalCb,
      );
    } finally {
      calloc.free(json);
      calloc.free(error);
    }
  }
}

class _NativeSession implements CallSession {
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

  @override
  Stream<EngineState> get states => _states.stream;

  @override
  Stream<Uint8List> get signaling => _outgoing.stream;

  @override
  void receiveSignaling(Uint8List data) {
    if (_stopped || data.isEmpty) return;
    final fn = _lib.lookupFunction<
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
    _lib
        .lookupFunction<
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
      lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('cc_stop')(Pointer<Void>.fromAddress(address));
    });
    _stateCb.close();
    _signalCb.close();
    await _states.close();
    await _outgoing.close();
  }
}
