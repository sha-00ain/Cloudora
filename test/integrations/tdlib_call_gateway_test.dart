import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloudora/domain/calls/call_models.dart';
import 'package:cloudora/integrations/telegram/tdlib_call_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final key = base64.encode(Uint8List(256));

  Map<String, dynamic> call(Map<String, dynamic> state, {bool out = true}) => {
    '@type': 'updateCall',
    'call': {
      'id': 3,
      'user_id': 9,
      'is_outgoing': out,
      'is_video': false,
      'state': state,
    },
  };

  test('maps call states', () {
    CallInfo? m(Map<String, dynamic> state) =>
        TdlibCallGateway.mapCall(call(state)['call']);
    expect(m({'@type': 'callStatePending'})!.phase, CallPhase.ringingOut);
    expect(
      TdlibCallGateway.mapCall(
        call({'@type': 'callStatePending'}, out: false)['call'],
      )!.phase,
      CallPhase.ringingIn,
    );
    expect(
      m({'@type': 'callStateExchangingKeys'})!.phase,
      CallPhase.connecting,
    );
    final ended = m({
      '@type': 'callStateDiscarded',
      'reason': {'@type': 'callDiscardReasonMissed'},
    })!;
    expect(ended.phase, CallPhase.ended);
    expect(ended.end, CallEnd.missed);
    expect(
      m({
        '@type': 'callStateError',
        'error': {'code': 1, 'message': 'x'},
      })!.end,
      CallEnd.failed,
    );
  });

  test('maps a ready call with both server kinds', () {
    final info = TdlibCallGateway.mapCall(
      call({
        '@type': 'callStateReady',
        'protocol': {
          'min_layer': 92,
          'max_layer': 92,
          'library_versions': ['2.4.4'],
        },
        'servers': [
          {
            'id': 1,
            'ip_address': '1.1.1.1',
            'ipv6_address': '',
            'port': 598,
            'type': {
              '@type': 'callServerTypeTelegramReflector',
              'peer_tag': 'AAAAAAAAAAAAAAAAAAAAAA==',
            },
          },
          {
            'id': 2,
            'ip_address': '2.2.2.2',
            'ipv6_address': '',
            'port': 3478,
            'type': {
              '@type': 'callServerTypeWebrtc',
              'username': 'u',
              'password': 'p',
              'supports_turn': true,
              'supports_stun': true,
            },
          },
        ],
        'config': '{}',
        'encryption_key': key,
        'emojis': ['😀'],
        'allow_p2p': true,
        'custom_parameters': '',
      })['call'],
    )!;
    final ready = info.ready!;
    expect(info.phase, CallPhase.connecting);
    expect(ready.servers, hasLength(2));
    expect(ready.servers.first.isReflector, isTrue);
    expect(ready.servers.last.supportsTurn, isTrue);
    expect(ready.versions, ['2.4.4']);
    expect(ready.encryptionKey, hasLength(256));
    expect(ready.emojis, ['😀']);
  });

  test('a ready call with a bad key is a failure', () {
    final info = TdlibCallGateway.mapCall(
      call({'@type': 'callStateReady', 'encryption_key': 'AAAA'})['call'],
    )!;
    expect(info.end, CallEnd.failed);
  });

  test('requests and updates', () async {
    final sent = <Map<String, dynamic>>[];
    // ignore: close_sinks
    final updates = StreamController<Map<String, dynamic>>.broadcast();
    final g = TdlibCallGateway(
      request: (r, {Duration? timeout}) async {
        sent.add(r);
        return r['@type'] == 'createCall' ? {'id': 3} : {'@type': 'ok'};
      },
      updates: updates.stream,
    );
    addTearDown(g.dispose);
    const proto = CallProtocolInfo(maxLayer: 92, versions: ['2.4.4']);
    expect(await g.create(9, proto), 3);
    expect(sent.single['@type'], 'createCall');
    expect(sent.single['user_id'], 9);
    expect((sent.single['protocol'] as Map)['library_versions'], ['2.4.4']);
    await g.accept(3, proto);
    await g.discard(3, disconnected: true, duration: 12);
    expect(sent.last['@type'], 'discardCall');
    expect(sent.last['duration'], 12);
    await g.sendSignaling(3, Uint8List.fromList([1, 2, 3]));
    expect(sent.last['data'], base64.encode([1, 2, 3]));

    final events = <CallEvent>[];
    g.events.listen(events.add);
    updates.add(call({'@type': 'callStatePending'}));
    updates.add({
      '@type': 'updateNewCallSignalingData',
      'call_id': 3,
      'data': base64.encode([4, 5]),
    });
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(2));
    expect((events.last as CallSignaling).data, [4, 5]);
  });
}
