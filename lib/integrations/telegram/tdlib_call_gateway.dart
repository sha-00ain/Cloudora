import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../domain/calls/call_gateway.dart';
import '../../domain/calls/call_models.dart';
import 'td_transport.dart';

/// [CallGateway] over TDLib: `createCall`, `acceptCall`, `discardCall`,
/// `sendCallSignalingData` and the `updateCall` / `updateNewCallSignalingData`
/// updates.
class TdlibCallGateway implements CallGateway {
  TdlibCallGateway({
    required TdLongRequest request,
    required Stream<Map<String, dynamic>> updates,
  }) : _request = request {
    _sub = updates.listen(_onUpdate);
  }

  final TdLongRequest _request;
  final _events = StreamController<CallEvent>.broadcast();
  final _names = <int, String>{};
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  Stream<CallEvent> get events => _events.stream;

  Future<void> dispose() async {
    await _sub?.cancel();
    await _events.close();
  }

  static Map<String, dynamic> protocolJson(CallProtocolInfo p) =>
      <String, dynamic>{
        '@type': 'callProtocol',
        'udp_p2p': true,
        'udp_reflector': true,
        'min_layer': 92,
        'max_layer': p.maxLayer,
        'library_versions': p.versions,
      };

  @override
  Future<int> create(
    int userId,
    CallProtocolInfo protocol, {
    bool video = false,
  }) async {
    final r = await _request(<String, dynamic>{
      '@type': 'createCall',
      'user_id': userId,
      'protocol': protocolJson(protocol),
      'is_video': video,
    });
    final id = r['id'];
    if (id is! int) throw StateError('createCall returned no id');
    return id;
  }

  @override
  Future<void> accept(int callId, CallProtocolInfo protocol) async {
    await _request(<String, dynamic>{
      '@type': 'acceptCall',
      'call_id': callId,
      'protocol': protocolJson(protocol),
    });
  }

  @override
  Future<void> discard(
    int callId, {
    required bool disconnected,
    required int duration,
  }) async {
    await _request(<String, dynamic>{
      '@type': 'discardCall',
      'call_id': callId,
      'is_disconnected': disconnected,
      'duration': duration,
      'is_video': false,
      'connection_id': 0,
    });
  }

  @override
  Future<void> sendSignaling(int callId, Uint8List data) async {
    await _request(<String, dynamic>{
      '@type': 'sendCallSignalingData',
      'call_id': callId,
      'data': base64.encode(data),
    });
  }

  @override
  Future<String> userName(int userId) async {
    final cached = _names[userId];
    if (cached != null) return cached;
    try {
      final u = await _request(<String, dynamic>{
        '@type': 'getUser',
        'user_id': userId,
      });
      return _names[userId] = '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'
          .trim();
    } on Object {
      return '';
    }
  }

  // ------------------------------------------------------------- updates

  void _onUpdate(Map<String, dynamic> u) {
    if (_events.isClosed) return;
    switch (u['@type']) {
      case 'updateCall':
        final call = mapCall(u['call']);
        if (call != null) _events.add(CallUpdated(call));
      case 'updateNewCallSignalingData':
        final id = u['call_id'];
        final data = u['data'];
        if (id is int && data is String) {
          try {
            _events.add(CallSignaling(id, base64.decode(data)));
          } on FormatException {
            // ignore a damaged packet; the engine copes with loss
          }
        }
    }
  }

  /// Turns a TDLib `call` object into a [CallInfo] (null when unusable).
  static CallInfo? mapCall(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final userId = raw['user_id'];
    if (id is! int || userId is! int) return null;
    final outgoing = raw['is_outgoing'] == true;
    final video = raw['is_video'] == true;
    final state = raw['state'];
    final type = state is Map ? state['@type'] : null;
    CallInfo make(
      CallPhase phase, {
      CallReady? ready,
      CallEnd? end,
      String? error,
    }) => CallInfo(
      id: id,
      userId: userId,
      isOutgoing: outgoing,
      isVideo: video,
      phase: phase,
      ready: ready,
      end: end,
      error: error,
    );
    switch (type) {
      case 'callStatePending':
        return make(outgoing ? CallPhase.ringingOut : CallPhase.ringingIn);
      case 'callStateExchangingKeys':
        return make(CallPhase.connecting);
      case 'callStateReady':
        final ready = _mapReady(state as Map<String, dynamic>);
        return ready == null
            ? make(CallPhase.ended, end: CallEnd.failed, error: 'bad ready')
            : make(CallPhase.connecting, ready: ready);
      case 'callStateHangingUp':
        return make(CallPhase.ended, end: CallEnd.hungUp);
      case 'callStateDiscarded':
        return make(
          CallPhase.ended,
          end: _mapReason(state as Map<String, dynamic>),
        );
      case 'callStateError':
        final e = (state as Map)['error'];
        return make(
          CallPhase.ended,
          end: CallEnd.failed,
          error: e is Map ? '${e['message'] ?? ''}' : null,
        );
    }
    return null;
  }

  static CallEnd _mapReason(Map<String, dynamic> state) {
    final reason = state['reason'];
    final type = reason is Map ? reason['@type'] : null;
    return switch (type) {
      'callDiscardReasonDeclined' => CallEnd.declined,
      'callDiscardReasonMissed' => CallEnd.missed,
      'callDiscardReasonDisconnected' => CallEnd.disconnected,
      _ => CallEnd.hungUp,
    };
  }

  static CallReady? _mapReady(Map<String, dynamic> state) {
    final key = state['encryption_key'];
    if (key is! String) return null;
    final Uint8List bytes;
    try {
      bytes = base64.decode(key);
    } on FormatException {
      return null;
    }
    if (bytes.length != 256) return null;
    final protocol = state['protocol'];
    final servers = <CallServer>[];
    final rawServers = state['servers'];
    if (rawServers is List) {
      for (final s in rawServers) {
        if (s is! Map) continue;
        final type = s['type'];
        final typeName = type is Map ? type['@type'] : null;
        final id = s['id'];
        final port = s['port'];
        if (id is! int || port is! int) continue;
        servers.add(
          CallServer(
            id: id,
            ipv4: '${s['ip_address'] ?? ''}',
            ipv6: '${s['ipv6_address'] ?? ''}',
            port: port,
            peerTag: typeName == 'callServerTypeTelegramReflector'
                ? '${(type as Map)['peer_tag'] ?? ''}'
                : null,
            username: typeName == 'callServerTypeWebrtc'
                ? '${(type as Map)['username'] ?? ''}'
                : '',
            password: typeName == 'callServerTypeWebrtc'
                ? '${(type as Map)['password'] ?? ''}'
                : '',
            supportsTurn:
                typeName == 'callServerTypeWebrtc' &&
                (type as Map)['supports_turn'] == true,
            supportsStun:
                typeName == 'callServerTypeWebrtc' &&
                (type as Map)['supports_stun'] == true,
          ),
        );
      }
    }
    return CallReady(
      minLayer: protocol is Map && protocol['min_layer'] is int
          ? protocol['min_layer'] as int
          : 92,
      maxLayer: protocol is Map && protocol['max_layer'] is int
          ? protocol['max_layer'] as int
          : 92,
      versions: protocol is Map && protocol['library_versions'] is List
          ? [for (final v in protocol['library_versions'] as List) '$v']
          : const <String>[],
      servers: servers,
      config: '${state['config'] ?? ''}',
      encryptionKey: bytes,
      allowP2p: state['allow_p2p'] == true,
      customParameters: '${state['custom_parameters'] ?? ''}',
      emojis: state['emojis'] is List
          ? [for (final e in state['emojis'] as List) '$e']
          : const <String>[],
    );
  }
}
