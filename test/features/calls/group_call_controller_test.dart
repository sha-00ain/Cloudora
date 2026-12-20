// ignore_for_file: close_sinks
import 'dart:async';

import 'dart:typed_data';

import 'package:cloudora/data/io/call_engine.dart'
    show CameraFrame, RemoteFrame;
import 'package:cloudora/data/io/call_platform.dart';
import 'package:cloudora/data/io/camera_feeder.dart';
import 'package:cloudora/data/io/screen_capture.dart';
import 'package:cloudora/data/io/group_call_engine.dart';
import 'package:cloudora/domain/calls/group_call.dart';
import 'package:cloudora/features/calls/group_call_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _Platform implements CallPlatform {
  bool mic = true;
  int begun = 0;
  int ended = 0;
  bool? speaker;

  @override
  Future<void> begin(String title) async => begun++;
  @override
  Future<void> end() async => ended++;
  @override
  Future<void> setSpeaker(bool on) async => speaker = on;
  @override
  Future<bool> ensureMicrophone() async => mic;
}

class _Session implements GroupSession {
  final connectedCtl = StreamController<bool>.broadcast();
  final levelsCtl = StreamController<GroupLevel>.broadcast();
  final removed = <int>[];
  String? response;
  bool? muted;
  bool stopped = false;

  @override
  Stream<bool> get connected => connectedCtl.stream;
  @override
  Stream<GroupLevel> get levels => levelsCtl.stream;
  final framesCtl = StreamController<GroupFrame>.broadcast();
  @override
  Stream<GroupFrame> get frames => framesCtl.stream;
  bool? camera;
  List<GroupVideoChannel> channels = const [];
  @override
  void setCameraEnabled(bool on) => camera = on;
  @override
  void pushCamera(CameraFrame frame) {}
  @override
  void pushScreen(
    Uint8List data,
    int stride,
    int width,
    int height, {
    bool bgra = false,
  }) {}
  @override
  bool grabScreen({int window = 0}) => true;
  @override
  bool grabCamera() => true;
  @override
  void stopGrabCamera() {}
  @override
  RemoteFrame? previewFrame() => null;
  @override
  void setVideoChannels(List<GroupVideoChannel> c) => channels = c;
  @override
  Future<GroupJoinPayload> emitJoin() async =>
      const GroupJoinPayload(77, '{"a":1}');
  @override
  void setJoinResponse(String json) => response = json;
  @override
  void setMuted(bool m) => muted = m;
  @override
  void removeSsrc(int ssrc) => removed.add(ssrc);
  @override
  void setVolume(int ssrc, double volume) {}
  @override
  Future<void> stop() async => stopped = true;
}

class _Engine implements GroupCallEngine {
  _Engine(this.session);
  final _Session session;
  final started = <GroupMode>[];
  _Session? screenSession;
  @override
  bool get available => true;
  @override
  List<ShareWindow> shareWindows() => const [ShareWindow(7, 'Notes')];
  @override
  Future<GroupSession> start({GroupMode mode = GroupMode.video}) async {
    started.add(mode);
    if (mode == GroupMode.screen || mode == GroupMode.screenAudio) {
      return screenSession = _Session();
    }
    return mode == GroupMode.video &&
            started.where((m) => m == GroupMode.video).length > 1
        ? (nextVideo = _Session())
        : session;
  }

  _Session? nextVideo;
}

class _Camera implements CameraFeeder {
  bool on = false;
  @override
  bool get supported => true;
  @override
  bool get native => false;
  @override
  Future<bool> start(
    void Function(CameraFrame frame) onFrame, {
    bool front = true,
  }) async => on = true;
  @override
  Future<bool> flip() async => true;
  @override
  Future<void> stop() async => on = false;
  @override
  Widget? preview() => on ? const SizedBox() : null;
}

class _Screen implements ScreenCapture {
  @override
  bool get supported => true;
  @override
  bool get native => true;
  @override
  void Function()? onEnded;
  @override
  Future<bool> start(void Function(ScreenFrame frame) onFrame) async => true;
  @override
  Future<void> stop() async {}
}

class _Gateway implements GroupCallGateway {
  final ctl = StreamController<GroupCallEvent>.broadcast();
  int? chatCall = 5;
  bool failJoin = false;
  bool failMute = false;
  bool canVideo = true;
  final calls = <String>[];

  @override
  Stream<GroupCallEvent> get events => ctl.stream;
  @override
  Future<int?> videoChatOf(int chatId) async => chatCall;
  @override
  Future<int> createVideoChat(int chatId, String title) async {
    calls.add('create');
    return 9;
  }

  @override
  Future<GroupCallInfo?> info(int id) async =>
      GroupCallInfo(id: id, canEnableVideo: canVideo);
  @override
  Future<String> join(
    int id, {
    required int audioSource,
    required String payload,
    required bool muted,
    bool video = false,
  }) async {
    calls.add('join:$id:$audioSource:$muted');
    if (failJoin) throw StateError('nope');
    return '{"answer":true}';
  }

  @override
  Future<void> setMyVideo(int id, bool enabled) async =>
      calls.add('video:$enabled');
  @override
  Future<String> startScreen(
    int id, {
    required int audioSource,
    required String payload,
  }) async {
    calls.add('screen:$audioSource');
    return '{"screen":true}';
  }

  @override
  Future<void> endScreen(int id) async => calls.add('endScreen');

  @override
  Future<void> leave(int id) async => calls.add('leave:$id');
  @override
  Future<void> loadParticipants(int id, {int limit = 100}) async =>
      calls.add('load');
  @override
  Future<void> setMyMuted(int id, bool muted) async {
    if (failMute) throw StateError('forbidden');
    calls.add('mute:$muted');
  }

  @override
  Future<String> chatTitle(int chatId) async => 'Team';
}

GroupParticipant _p(
  String key,
  String name,
  int ssrc, {
  bool me = false,
  bool muted = false,
}) => GroupParticipant(
  key: key,
  name: name,
  audioSource: ssrc,
  isMe: me,
  muted: muted,
);

void main() {
  late _Gateway gateway;
  late _Session session;
  late _Platform platform;
  late GroupCallController c;
  late _Engine engine;
  late _Camera camera;

  setUp(() {
    gateway = _Gateway();
    session = _Session();
    platform = _Platform();
    engine = _Engine(session);
    camera = _Camera();
    c = GroupCallController(
      gateway: gateway,
      engine: engine,
      platform: platform,
      camera: camera,
      screen: _Screen(),
    );
  });

  tearDown(() async {
    if (c.visible) await c.leave();
    c.dispose();
  });

  test('open joins muted, passes the payload and applies the answer', () async {
    expect(await c.open(1), GroupOpenResult.joined);
    expect(gateway.calls, containsAllInOrder(['join:5:77:true']));
    expect(session.response, '{"answer":true}');
    expect(c.title, 'Team');
    expect(c.muted, isTrue);
    expect(c.phase, GroupCallPhase.connecting);
    session.connectedCtl.add(true);
    await Future<void>.delayed(Duration.zero);
    expect(c.phase, GroupCallPhase.connected);
  });

  test('no running voice chat is reported, nothing is joined', () async {
    gateway.chatCall = null;
    expect(await c.open(1), GroupOpenResult.noVoiceChat);
    expect(c.visible, isFalse);
    expect(platform.begun, 0);
  });

  test('startNew creates a voice chat first', () async {
    expect(await c.startNew(1), GroupOpenResult.joined);
    expect(gateway.calls.first, 'create');
    expect(gateway.calls, contains('join:9:77:true'));
  });

  test('denied microphone stops before anything starts', () async {
    platform.mic = false;
    expect(await c.open(1), GroupOpenResult.failed);
    expect(c.notice, GroupCallNotice.microphoneDenied);
    expect(c.visible, isFalse);
  });

  test('a failed join leaves cleanly and says so', () async {
    gateway.failJoin = true;
    expect(await c.open(1), GroupOpenResult.failed);
    expect(c.notice, GroupCallNotice.joinFailed);
    expect(c.visible, isFalse);
    expect(session.stopped, isTrue);
    expect(platform.ended, 1);
  });

  test('participants arrive, speak by ssrc and leave', () async {
    await c.open(1);
    gateway.ctl.add(GroupParticipantChanged(5, _p('u1', 'Zed', 11)));
    gateway.ctl.add(GroupParticipantChanged(5, _p('u2', 'Amy', 12)));
    gateway.ctl.add(GroupParticipantChanged(6, _p('u3', 'Other call', 13)));
    await Future<void>.delayed(Duration.zero);
    expect(c.participants.map((p) => p.name), ['Amy', 'Zed']);

    session.levelsCtl.add(const GroupLevel(11, 0.8, true));
    await Future<void>.delayed(Duration.zero);
    expect(c.participants.first.name, 'Zed');
    expect(c.participants.first.speaking, isTrue);

    gateway.ctl.add(GroupParticipantChanged(5, _p('u1', 'Zed', 0), left: true));
    await Future<void>.delayed(Duration.zero);
    expect(c.participants.map((p) => p.name), ['Amy']);
    expect(session.removed, [11]);
  });

  test('me is listed first', () async {
    await c.open(1);
    gateway.ctl.add(GroupParticipantChanged(5, _p('u1', 'Amy', 11)));
    gateway.ctl.add(GroupParticipantChanged(5, _p('u9', 'Zoe', 12, me: true)));
    await Future<void>.delayed(Duration.zero);
    expect(c.participants.first.isMe, isTrue);
  });

  test(
    'unmute goes to the engine and Telegram; a refusal rolls back',
    () async {
      await c.open(1);
      await c.toggleMute();
      expect(c.muted, isFalse);
      expect(session.muted, isFalse);
      expect(gateway.calls, contains('mute:false'));

      gateway.failMute = true;
      await c.toggleMute();
      expect(c.muted, isFalse, reason: 'rolled back to the previous state');
      expect(c.notice, GroupCallNotice.cannotUnmute);
    },
  );

  test('Telegram muting us mutes the engine', () async {
    await c.open(1);
    await c.toggleMute();
    gateway.ctl.add(
      GroupParticipantChanged(5, _p('u9', 'Me', 12, me: true, muted: true)),
    );
    await Future<void>.delayed(Duration.zero);
    expect(c.muted, isTrue);
    expect(session.muted, isTrue);
  });

  test('leave tells Telegram, stops the engine and hides the screen', () async {
    await c.open(1);
    await c.leave();
    expect(gateway.calls, contains('leave:5'));
    expect(session.stopped, isTrue);
    expect(c.visible, isFalse);
  });

  test(
    'remote video streams are handed to the engine, own and paused ones are not',
    () async {
      await c.open(1);
      const info = GroupVideoInfo(
        endpoint: 'ep1',
        groups: [
          (semantics: 'SIM', ssrcs: [1, 2, 3]),
        ],
      );
      gateway.ctl.add(
        GroupParticipantChanged(
          5,
          const GroupParticipant(
            key: 'u1',
            name: 'Amy',
            audioSource: 11,
            video: info,
          ),
        ),
      );
      gateway.ctl.add(
        GroupParticipantChanged(
          5,
          const GroupParticipant(
            key: 'u2',
            name: 'Bob',
            audioSource: 12,
            video: GroupVideoInfo(endpoint: 'ep2', groups: [], paused: true),
          ),
        ),
      );
      gateway.ctl.add(
        GroupParticipantChanged(
          5,
          const GroupParticipant(
            key: 'u9',
            name: 'Me',
            audioSource: 13,
            isMe: true,
            video: info,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(session.channels.map((e) => e.endpoint), ['ep1']);
      expect(session.channels.single.groups.single.ssrcs, [1, 2, 3]);
      expect(c.videoTiles.map((t) => t.endpoint), ['ep1']);
    },
  );

  test('frames land on the listenable of their endpoint', () async {
    await c.open(1);
    final listenable = c.frameOf('ep1');
    session.framesCtl.add(GroupFrame('ep1', RemoteFrame(2, 2, Uint8List(16))));
    await Future<void>.delayed(Duration.zero);
    expect(listenable.value?.width, 2);
  });

  test(
    'screen sharing runs in its own instance and is announced to Telegram',
    () async {
      await c.open(1);
      await Future<void>.delayed(Duration.zero);
      expect(c.canShareScreen, isTrue);
      await c.toggleScreen();
      expect(engine.started, contains(GroupMode.screen));
      expect(gateway.calls, contains('screen:77'));
      expect(engine.screenSession!.response, '{"screen":true}');
      expect(c.sharingScreen, isTrue);
      await c.toggleScreen();
      expect(gateway.calls, contains('endScreen'));
      expect(engine.screenSession!.stopped, isTrue);
      expect(c.sharingScreen, isFalse);
    },
  );

  test(
    'sharing with computer sound starts the screen-audio engine mode',
    () async {
      await c.open(1);
      await Future<void>.delayed(Duration.zero);
      expect(c.canShareSystemAudio, isTrue);
      await c.toggleScreen(window: 7, audio: true);
      expect(engine.started, contains(GroupMode.screenAudio));
      expect(c.shareWindows.single.id, 7);
    },
  );

  test('no screen sharing or camera when Telegram disallows video', () async {
    gateway.canVideo = false;
    await c.open(1);
    await Future<void>.delayed(Duration.zero);
    expect(c.canShareScreen, isFalse);
    expect(c.canCamera, isFalse);
  });

  test('camera added after joining means joining again with video', () async {
    await c.open(1);
    await Future<void>.delayed(Duration.zero);
    expect(c.canCamera, isTrue);
    await c.toggleCamera();
    expect(gateway.calls, contains('leave:5'));
    expect(gateway.calls.where((e) => e.startsWith('join:')).length, 2);
    expect(c.cameraOn, isTrue);
    expect(camera.on, isTrue);
    expect(engine.nextVideo!.camera, isTrue);
    // Already announced: later toggles only tell Telegram.
    await c.toggleCamera();
    expect(c.cameraOn, isFalse);
    expect(gateway.calls, contains('video:false'));
    await c.toggleCamera();
    expect(gateway.calls, contains('video:true'));
    expect(c.cameraOn, isTrue);
  });

  test('speaker toggle reaches the platform', () async {
    await c.open(1);
    await c.toggleSpeaker();
    expect(platform.speaker, isTrue);
    expect(c.speaker, isTrue);
  });
}
