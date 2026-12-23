import 'dart:async';
import 'dart:typed_data';

import 'package:cloudora/data/io/call_engine.dart';
import 'package:cloudora/data/io/call_platform.dart';
import 'package:cloudora/domain/calls/call_gateway.dart';
import 'package:cloudora/domain/calls/call_models.dart';

CallReady readyFixture({List<String> versions = const ['2.4.4', '5.0.0']}) =>
    CallReady(
      minLayer: 92,
      maxLayer: 92,
      versions: versions,
      servers: const [
        CallServer(
          id: 1,
          ipv4: '1.2.3.4',
          ipv6: '',
          port: 598,
          peerTag: 'AAAAAAAAAAAAAAAAAAAAAA==',
        ),
      ],
      config:
          '{"call_connect_timeout_ms":15000,"call_packet_timeout_ms":10000}',
      encryptionKey: Uint8List(256),
      allowP2p: true,
      customParameters: '',
      emojis: const ['😀', '🚀', '🌟', '🎈'],
    );

class FakeCallGateway implements CallGateway {
  final controller = StreamController<CallEvent>.broadcast();
  final created = <int>[];
  final accepted = <int>[];
  final discarded = <({int id, bool disconnected, int duration})>[];
  final signalsSent = <Uint8List>[];
  bool failCreate = false;

  @override
  Stream<CallEvent> get events => controller.stream;

  @override
  Future<int> create(
    int userId,
    CallProtocolInfo protocol, {
    bool video = false,
  }) async {
    if (failCreate) throw StateError('no');
    created.add(userId);
    return 77;
  }

  @override
  Future<void> accept(int callId, CallProtocolInfo protocol) async =>
      accepted.add(callId);

  @override
  Future<void> discard(
    int callId, {
    required bool disconnected,
    required int duration,
  }) async => discarded.add((
    id: callId,
    disconnected: disconnected,
    duration: duration,
  ));

  @override
  Future<void> sendSignaling(int callId, Uint8List data) async =>
      signalsSent.add(data);

  @override
  Future<String> userName(int userId) async => 'Rahim';

  void emit(CallEvent e) => controller.add(e);
}

class FakeCallSession implements CallSession {
  // ignore: close_sinks
  final stateController = StreamController<EngineState>.broadcast();
  // ignore: close_sinks
  final outController = StreamController<Uint8List>.broadcast();
  final received = <Uint8List>[];
  bool? muted;
  bool stopped = false;

  @override
  Stream<EngineState> get states => stateController.stream;
  @override
  Stream<Uint8List> get signaling => outController.stream;
  @override
  void receiveSignaling(Uint8List data) => received.add(data);
  @override
  void setMuted(bool m) => muted = m;
  @override
  Future<void> stop() async => stopped = true;
}

class FakeCallEngine implements CallEngine {
  FakeCallEngine({this.isAvailable = true});
  final bool isAvailable;
  final session = FakeCallSession();
  final configs = <Map<String, dynamic>>[];
  bool failStart = false;

  @override
  bool get available => isAvailable;
  @override
  CallProtocolInfo? get protocol => isAvailable
      ? const CallProtocolInfo(maxLayer: 92, versions: ['2.4.4', '3.0.0'])
      : null;
  @override
  Future<CallSession> start(Map<String, dynamic> config) async {
    if (failStart) throw const CallEngineException('boom');
    configs.add(config);
    return session;
  }
}

class FakeCallPlatform implements CallPlatform {
  bool micAllowed = true;
  final log = <String>[];
  @override
  Future<void> begin(String title) async => log.add('begin');
  @override
  Future<void> end() async => log.add('end');
  @override
  Future<void> setSpeaker(bool on) async => log.add('speaker:$on');
  @override
  Future<bool> ensureMicrophone() async => micAllowed;
}
