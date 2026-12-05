import 'dart:async';
import 'dart:typed_data';

import 'package:cloudora/data/io/call_engine.dart';
import 'package:cloudora/domain/calls/call_models.dart';
import 'package:cloudora/features/calls/call_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_call.dart';

void main() {
  late FakeCallGateway gateway;
  late FakeCallEngine engine;
  late FakeCallPlatform platform;
  late CallController c;

  setUp(() {
    gateway = FakeCallGateway();
    engine = FakeCallEngine();
    platform = FakeCallPlatform();
    c = CallController(
      gateway: gateway,
      engine: engine,
      platform: platform,
      endedLinger: const Duration(milliseconds: 20),
    );
  });
  tearDown(() => c.dispose());

  CallInfo info(
    CallPhase phase, {
    bool outgoing = true,
    CallReady? ready,
    CallEnd? end,
  }) => CallInfo(
    id: 77,
    userId: 5,
    isOutgoing: outgoing,
    phase: phase,
    ready: ready,
    end: end,
  );

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test(
    'outgoing call: ring, ready starts the engine, established is active',
    () async {
      await c.start(5);
      expect(gateway.created, [5]);
      expect(c.call!.phase, CallPhase.ringingOut);
      expect(c.peerName, 'Rahim');

      gateway.emit(
        CallUpdated(info(CallPhase.connecting, ready: readyFixture())),
      );
      await settle();
      await settle();
      expect(engine.configs, hasLength(1));
      expect(engine.configs.single['version'], '2.4.4');
      expect(engine.configs.single['outgoing'], isTrue);
      expect(platform.log, contains('begin'));

      engine.session.stateController.add(EngineState.established);
      await settle();
      expect(c.call!.phase, CallPhase.active);

      // signalling both ways
      engine.session.outController.add(Uint8List.fromList([1, 2]));
      await settle();
      expect(gateway.signalsSent.single, [1, 2]);
      gateway.emit(CallSignaling(77, Uint8List.fromList([9])));
      await settle();
      expect(engine.session.received.single, [9]);
    },
  );

  test('signalling that arrives before the engine is buffered', () async {
    await c.start(5);
    gateway.emit(CallSignaling(77, Uint8List.fromList([7])));
    await settle();
    gateway.emit(
      CallUpdated(info(CallPhase.connecting, ready: readyFixture())),
    );
    await settle();
    await settle();
    expect(engine.session.received.single, [7]);
  });

  test('hang up discards and shows the ended card, then clears', () async {
    await c.start(5);
    await c.decline();
    expect(gateway.discarded.single.id, 77);
    expect(c.call!.phase, CallPhase.ended);
    expect(platform.log, contains('end'));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(c.call, isNull);
  });

  test('incoming call can be answered', () async {
    gateway.emit(CallUpdated(info(CallPhase.ringingIn, outgoing: false)));
    await settle();
    await settle();
    expect(c.call!.phase, CallPhase.ringingIn);
    await c.accept();
    expect(gateway.accepted, [77]);
    expect(c.call!.phase, CallPhase.connecting);
  });

  test('incoming call can be declined', () async {
    gateway.emit(CallUpdated(info(CallPhase.ringingIn, outgoing: false)));
    await settle();
    await settle();
    await c.decline();
    expect(gateway.discarded.single.disconnected, isFalse);
    expect(c.call!.end, CallEnd.declined);
  });

  test('a second incoming call while busy is declined', () async {
    await c.start(5);
    gateway.emit(
      const CallUpdated(
        CallInfo(
          id: 88,
          userId: 6,
          isOutgoing: false,
          phase: CallPhase.ringingIn,
        ),
      ),
    );
    await settle();
    expect(gateway.discarded.single.id, 88);
    expect(c.call!.id, 77);
  });

  test('Telegram ending the call stops the engine', () async {
    await c.start(5);
    gateway.emit(
      CallUpdated(info(CallPhase.connecting, ready: readyFixture())),
    );
    await settle();
    await settle();
    gateway.emit(CallUpdated(info(CallPhase.ended, end: CallEnd.declined)));
    await settle();
    expect(c.call!.phase, CallPhase.ended);
    expect(engine.session.stopped, isTrue);
  });

  test('no shared protocol version hangs up with a notice', () async {
    await c.start(5);
    gateway.emit(
      CallUpdated(
        info(CallPhase.connecting, ready: readyFixture(versions: ['9.9.9'])),
      ),
    );
    await settle();
    await settle();
    expect(c.notice, CallNotice.noCommonVersion);
    expect(gateway.discarded.single.disconnected, isTrue);
  });

  test('engine start failure hangs up with a notice', () async {
    engine.failStart = true;
    await c.start(5);
    gateway.emit(
      CallUpdated(info(CallPhase.connecting, ready: readyFixture())),
    );
    await settle();
    await settle();
    expect(c.notice, CallNotice.engineFailed);
    expect(c.call!.phase, CallPhase.ended);
  });

  test('microphone refused: no call is made', () async {
    platform.micAllowed = false;
    await c.start(5);
    expect(gateway.created, isEmpty);
    expect(c.notice, CallNotice.microphoneDenied);
    expect(c.call, isNull);
  });

  test('create failure gives a notice', () async {
    gateway.failCreate = true;
    await c.start(5);
    expect(c.notice, CallNotice.startFailed);
    expect(c.call, isNull);
  });

  test('mute and speaker', () async {
    await c.start(5);
    gateway.emit(
      CallUpdated(info(CallPhase.connecting, ready: readyFixture())),
    );
    await settle();
    await settle();
    c.toggleMute();
    expect(engine.session.muted, isTrue);
    await c.toggleSpeaker();
    expect(platform.log, contains('speaker:true'));
  });

  test('without an engine nothing rings and no call starts', () async {
    final none = CallController(
      gateway: gateway,
      engine: FakeCallEngine(isAvailable: false),
      platform: platform,
    );
    addTearDown(none.dispose);
    expect(none.supported, isFalse);
    await none.start(5);
    gateway.emit(CallUpdated(info(CallPhase.ringingIn, outgoing: false)));
    await settle();
    expect(none.call, isNull);
    expect(gateway.created, isEmpty);
    expect(gateway.discarded, isEmpty);
  });
}
