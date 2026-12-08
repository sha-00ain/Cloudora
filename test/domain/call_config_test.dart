import 'dart:convert';

import 'package:cloudora/domain/calls/call_config.dart';
import 'package:cloudora/domain/calls/call_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_call.dart';

void main() {
  test('pickVersion takes the newest shared version', () {
    expect(
      pickVersion(['2.4.4', '5.0.0', '9.0.0'], ['2.4.4', '5.0.0']),
      '5.0.0',
    );
    expect(pickVersion(['10.0.0', '9.0.0'], ['9.0.0', '10.0.0']), '10.0.0');
    expect(pickVersion(['1.0.0'], ['2.0.0']), isNull);
  });

  test('config carries key, endpoints and timeouts', () {
    final cfg = buildEngineConfig(
      readyFixture(),
      outgoing: false,
      localVersions: ['2.4.4'],
      localMaxLayer: 92,
    )!;
    expect(cfg['version'], '2.4.4');
    expect(cfg['outgoing'], isFalse);
    expect(base64.decode(cfg['key'] as String), hasLength(256));
    expect(cfg['initTimeout'], 15.0);
    expect(cfg['receiveTimeout'], 10.0);
    final endpoints = cfg['endpoints'] as List;
    expect(endpoints.single['peerTag'], 'AAAAAAAAAAAAAAAAAAAAAA==');
    expect(cfg['rtcServers'], isEmpty);
  });

  test('WebRTC servers become STUN and TURN entries', () {
    final ready = CallReady(
      minLayer: 92,
      maxLayer: 92,
      versions: const ['5.0.0'],
      servers: const [
        CallServer(
          id: 2,
          ipv4: '5.6.7.8',
          ipv6: '',
          port: 3478,
          username: 'u',
          password: 'p',
          supportsStun: true,
          supportsTurn: true,
        ),
      ],
      config: 'not json',
      encryptionKey: readyFixture().encryptionKey,
      allowP2p: false,
      customParameters: '',
      emojis: const [],
    );
    final cfg = buildEngineConfig(
      ready,
      outgoing: true,
      localVersions: ['5.0.0'],
      localMaxLayer: 92,
    )!;
    final servers = cfg['rtcServers'] as List;
    expect(servers, hasLength(2));
    expect(servers.first['turn'], isFalse);
    expect(servers.last['turn'], isTrue);
    expect(servers.last['login'], 'u');
    expect(cfg['initTimeout'], 30.0);
  });

  test('no shared version gives null', () {
    expect(
      buildEngineConfig(
        readyFixture(versions: ['1.0.0']),
        outgoing: true,
        localVersions: ['2.4.4'],
        localMaxLayer: 92,
      ),
      isNull,
    );
  });
}
