import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'td_transport.dart';

/// Name of the TDLib JSON shared library per platform. The binaries are built
/// in CI from a pinned TDLib commit (see docs/TELEGRAM_INTEGRATION.md).
String defaultTdJsonLibraryName() {
  if (Platform.isAndroid) return 'libtdjson.so';
  if (Platform.isWindows) return 'tdjson.dll';
  throw UnsupportedError('Cloudora supports Android and Windows only.');
}

typedef _CreateClientIdNative = Int32 Function();
typedef _CreateClientId = int Function();
typedef _SendNative = Void Function(Int32, Pointer<Utf8>);
typedef _Send = void Function(int, Pointer<Utf8>);
typedef _ReceiveNative = Pointer<Utf8> Function(Double);
typedef _Receive = Pointer<Utf8> Function(double);

/// Real transport: calls `td_create_client_id` / `td_send` on the calling
/// isolate and runs the blocking `td_receive` loop on a background isolate.
final class TdFfiTransport implements TdTransport {
  TdFfiTransport._(this._send, this._clientId);

  /// Loads the native library and starts the receive loop.
  /// Throws [UnsupportedError] / [ArgumentError] when the library is missing.
  static Future<TdFfiTransport> start({String? libraryName}) async {
    final name = libraryName ?? defaultTdJsonLibraryName();
    final lib = DynamicLibrary.open(name);
    final createClientId = lib
        .lookupFunction<_CreateClientIdNative, _CreateClientId>(
          'td_create_client_id',
        );
    final send = lib.lookupFunction<_SendNative, _Send>('td_send');

    _ensureReceiver(name);
    final transport = TdFfiTransport._(send, createClientId());
    _clients[transport._clientId] = transport;
    return transport;
  }

  // td_receive returns the updates of EVERY client in the process. One shared
  // receive loop therefore hands each message to the client it belongs to
  // (by "@client_id"). With one loop per client, a closing account's loop
  // could steal or misdeliver another account's messages, e.g. its "closed"
  // event, which made the app think the new session had ended.
  static final _clients = <int, TdFfiTransport>{};
  static ReceivePort? _sharedPort;

  static void _ensureReceiver(String name) {
    if (_sharedPort != null) return;
    final port = ReceivePort();
    _sharedPort = port;
    port.listen((Object? message) {
      if (message is! String) return;
      final Object? decoded;
      try {
        decoded = jsonDecode(message);
      } on FormatException {
        return;
      }
      if (decoded is! Map<String, dynamic>) return;
      final id = decoded['@client_id'];
      final target = id is int ? _clients[id] : null;
      target?._handle(decoded);
    });
    unawaited(
      Isolate.spawn<List<Object>>(_receiveLoop, <Object>[port.sendPort, name]),
    );
  }

  final _Send _send;
  final int _clientId;

  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  var _nextExtra = 1;
  var _closed = false;

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  void _handle(Map<String, dynamic> decoded) {
    final extra = decoded['@extra'];
    if (extra is int && _pending.containsKey(extra)) {
      final completer = _pending.remove(extra)!;
      if (decoded['@type'] == 'error') {
        completer.completeError(
          TdError(
            (decoded['code'] as num?)?.toInt() ?? 0,
            (decoded['message'] as String?) ?? '',
          ),
        );
      } else {
        completer.complete(decoded);
      }
      return;
    }
    if (!_updates.isClosed) _updates.add(decoded);
  }

  @override
  Future<Map<String, dynamic>> send(
    Map<String, dynamic> request, {
    Duration timeout = const Duration(seconds: 30),
  }) {
    if (_closed) {
      return Future<Map<String, dynamic>>.error(
        StateError('TDLib transport is closed'),
      );
    }
    final extra = _nextExtra++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[extra] = completer;

    final payload = jsonEncode(<String, dynamic>{...request, '@extra': extra});
    final native = payload.toNativeUtf8();
    try {
      _send(_clientId, native);
    } finally {
      // td_send copies the request before returning.
      calloc.free(native);
    }
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(extra);
        throw TimeoutException('TDLib request timed out', timeout);
      },
    );
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _clients.remove(_clientId);
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(StateError('TDLib transport closed'));
    }
    _pending.clear();
    await _updates.close();
  }
}

/// Runs on a background isolate: blocks inside td_receive and forwards each
/// JSON string to the main isolate. The returned pointer is only valid until
/// the next td_receive call, so it is copied immediately.
void _receiveLoop(List<Object> args) {
  final sendPort = args[0] as SendPort;
  final lib = DynamicLibrary.open(args[1] as String);
  final receive = lib.lookupFunction<_ReceiveNative, _Receive>('td_receive');
  while (true) {
    final ptr = receive(1.0);
    if (ptr.address == 0) continue;
    sendPort.send(ptr.toDartString());
  }
}
