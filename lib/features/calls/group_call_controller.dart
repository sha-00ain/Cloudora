import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Widget;

import '../../data/io/call_engine.dart' show RemoteFrame;
import '../../data/io/call_platform.dart';
import '../../data/io/camera_feeder.dart';
import '../../data/io/group_call_engine.dart';
import '../../data/io/screen_capture.dart';
import '../../domain/calls/group_call.dart';
import 'self_view.dart';

enum GroupCallPhase { idle, connecting, connected }

enum GroupCallNotice {
  microphoneDenied,
  joinFailed,
  engineFailed,
  cannotUnmute,
  cameraDenied,
  screenFailed,
  videoNotAllowed,
}

/// What [GroupCallController.open] found.
enum GroupOpenResult { joined, noVoiceChat, failed }

/// One voice chat at a time: glues Telegram's signalling
/// ([GroupCallGateway]) to the group audio engine ([GroupCallEngine]).
class GroupCallController extends ChangeNotifier {
  GroupCallController({
    required GroupCallGateway gateway,
    required GroupCallEngine engine,
    required CallPlatform platform,
    CameraFeeder? camera,
    ScreenCapture screen = const NoScreenCapture(),
  }) : _gateway = gateway,
       _engine = engine,
       _platform = platform,
       _camera = camera,
       _screen = screen {
    _screen.onEnded = () {
      if (_screenSession != null) unawaited(toggleScreen());
    };
  }

  final CameraFeeder? _camera;
  final ScreenCapture _screen;

  final GroupCallGateway _gateway;
  final GroupCallEngine _engine;
  final CallPlatform _platform;

  GroupCallPhase _phase = GroupCallPhase.idle;
  GroupSession? _session;
  int? _callId;
  int _chatId = 0;
  String _title = '';
  final _people = <String, GroupParticipant>{};
  StreamSubscription<GroupCallEvent>? _eventSub;
  StreamSubscription<bool>? _connectedSub;
  StreamSubscription<GroupLevel>? _levelSub;
  StreamSubscription<GroupFrame>? _frameSub;
  GroupSession? _screenSession;
  bool _cameraOn = false;
  bool _videoAnnounced = false;
  bool _canVideo = false;
  String _channelsKey = '';
  final _frames = <String, ValueNotifier<RemoteFrame?>>{};
  Timer? _ticker;
  int _seconds = 0;
  bool _muted = true;
  bool _speaker = false;
  GroupCallNotice? _notice;
  bool _disposed = false;
  bool _busy = false;

  bool get supported => _engine.available;
  bool get visible => _phase != GroupCallPhase.idle;
  GroupCallPhase get phase => _phase;
  String get title => _title;
  bool get muted => _muted;
  bool get speaker => _speaker;
  int get seconds => _seconds;
  GroupCallNotice? get notice => _notice;

  /// Telegram allows video here and this device has a camera feeder.
  bool get canCamera => _camera != null && _camera.supported && _canVideo;
  bool get cameraOn => _cameraOn;
  bool get canShareScreen => _screen.supported && _canVideo;

  /// Windows can add the computer's sound to a screen share.
  bool get canShareSystemAudio => _screen.native;

  /// Windows that can be shared instead of the whole screen.
  List<ShareWindow> get shareWindows =>
      _screen.native ? _engine.shareWindows() : const [];
  bool get sharingScreen => _screenSession != null;
  Widget? get cameraPreview {
    final camera = _camera;
    if (camera == null) return null;
    if (!camera.native) return camera.preview();
    final session = _session;
    return session == null ? null : NativeSelfView(fetch: session.previewFrame);
  }

  /// Live picture of [endpoint] (a participant's camera or screen).
  ValueListenable<RemoteFrame?> frameOf(String endpoint) =>
      _frames.putIfAbsent(endpoint, () => ValueNotifier<RemoteFrame?>(null));

  /// Participants: the speaking ones first, then by name.
  List<GroupParticipant> get participants {
    final list = _people.values.toList()
      ..sort((a, b) {
        if (a.isMe != b.isMe) return a.isMe ? -1 : 1;
        if (a.speaking != b.speaking) return a.speaking ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return list;
  }

  void clearNotice() {
    _notice = null;
    _notify();
  }

  /// Joins the running voice chat of [chatId].
  Future<GroupOpenResult> open(int chatId) async {
    if (visible || _busy || !_engine.available) return GroupOpenResult.failed;
    _busy = true;
    try {
      final id = await _gateway.videoChatOf(chatId);
      if (id == null) return GroupOpenResult.noVoiceChat;
      return await _join(chatId, id);
    } on Object {
      _notice = GroupCallNotice.joinFailed;
      _notify();
      return GroupOpenResult.failed;
    } finally {
      _busy = false;
    }
  }

  /// Starts a new voice chat in [chatId] and joins it (needs admin rights).
  Future<GroupOpenResult> startNew(int chatId) async {
    if (visible || _busy || !_engine.available) return GroupOpenResult.failed;
    _busy = true;
    try {
      final id = await _gateway.createVideoChat(chatId, '');
      return await _join(chatId, id);
    } on Object {
      _notice = GroupCallNotice.joinFailed;
      _notify();
      return GroupOpenResult.failed;
    } finally {
      _busy = false;
    }
  }

  Future<GroupOpenResult> _join(
    int chatId,
    int callId, {
    bool video = false,
  }) async {
    if (!await _platform.ensureMicrophone()) {
      _notice = GroupCallNotice.microphoneDenied;
      _notify();
      return GroupOpenResult.failed;
    }
    _chatId = chatId;
    _callId = callId;
    _cameraOn = false;
    _videoAnnounced = false;
    _canVideo = false;
    _channelsKey = '';
    _people.clear();
    _muted = true;
    _speaker = false;
    _seconds = 0;
    _title = await _gateway.chatTitle(chatId);
    _phase = GroupCallPhase.connecting;
    _notify();
    GroupSession session;
    try {
      await _platform.begin(_title);
      session = await _engine.start(mode: GroupMode.video);
    } on Object {
      _notice = GroupCallNotice.engineFailed;
      await _reset();
      return GroupOpenResult.failed;
    }
    _session = session;
    _connectedSub = session.connected.listen(_onConnected);
    _levelSub = session.levels.listen(_onLevel);
    _frameSub = session.frames.listen(_onFrame);
    _eventSub = _gateway.events.listen(_onEvent);
    try {
      if (video) {
        session.setCameraEnabled(true);
        if (!await _startCamera(session)) {
          session.setCameraEnabled(false);
          video = false;
        }
      }
      final payload = await session.emitJoin();
      final answer = await _gateway.join(
        callId,
        audioSource: payload.audioSsrc,
        payload: payload.json,
        muted: true,
        video: video,
      );
      _videoAnnounced = video;
      _cameraOn = video;
      unawaited(_refreshCanVideo(callId));
      if (_session != session) return GroupOpenResult.failed; // left meanwhile
      session.setJoinResponse(answer);
      unawaited(_gateway.loadParticipants(callId).catchError((Object _) {}));
      return GroupOpenResult.joined;
    } on Object {
      _notice = GroupCallNotice.joinFailed;
      await leave();
      return GroupOpenResult.failed;
    }
  }

  Future<bool> _startCamera(GroupSession session) async {
    final camera = _camera;
    if (camera == null || !camera.supported) return false;
    final ok = camera.native
        ? session.grabCamera()
        : await camera.start(session.pushCamera);
    if (!ok) _notice = GroupCallNotice.cameraDenied;
    return ok;
  }

  Future<void> _refreshCanVideo(int callId) async {
    try {
      final info = await _gateway.info(callId);
      _canVideo = info?.canEnableVideo ?? false;
    } on Object {
      _canVideo = false;
    }
    _notify();
  }

  void _onFrame(GroupFrame f) {
    final n = _frames[f.endpoint];
    if (n != null) n.value = f.frame;
  }

  /// Tells the engine which remote videos to receive.
  void _syncChannels() {
    final session = _session;
    if (session == null) return;
    final channels = <GroupVideoChannel>[];
    for (final p in _people.values) {
      if (p.isMe) continue;
      final v = p.video;
      if (v != null && !v.paused) {
        channels.add(
          GroupVideoChannel(
            endpoint: v.endpoint,
            audioSsrc: p.audioSource,
            groups: v.groups,
          ),
        );
      }
      final sc = p.screen;
      if (sc != null && !sc.paused) {
        channels.add(
          GroupVideoChannel(
            endpoint: sc.endpoint,
            audioSsrc: p.screenAudioSource,
            groups: sc.groups,
            quality: 2,
          ),
        );
      }
    }
    final key = channels.map((c) => '${c.endpoint}:${c.quality}').join('|');
    if (key == _channelsKey) return;
    _channelsKey = key;
    session.setVideoChannels(channels);
  }

  /// People with a camera or screen on, for the video grid.
  List<({GroupParticipant person, String endpoint, bool screen})>
  get videoTiles => [
    for (final p in participants)
      if (!p.isMe) ...[
        if (p.screen case final sc? when !sc.paused)
          (person: p, endpoint: sc.endpoint, screen: true),
        if (p.video case final v? when !v.paused)
          (person: p, endpoint: v.endpoint, screen: false),
      ],
  ];

  Future<void> toggleCamera() async {
    final id = _callId;
    final session = _session;
    if (id == null || session == null || !canCamera || _busy) return;
    _busy = true;
    try {
      if (_cameraOn) {
        _cameraOn = false;
        session.setCameraEnabled(false);
        session.stopGrabCamera();
        await _camera?.stop();
        await _gateway.setMyVideo(id, false);
      } else if (_videoAnnounced) {
        session.setCameraEnabled(true);
        if (!await _startCamera(session)) {
          session.setCameraEnabled(false);
        } else {
          _cameraOn = true;
          await _gateway.setMyVideo(id, true);
        }
      } else {
        await _rejoinWithVideo(id);
      }
    } on Object {
      _notice = GroupCallNotice.videoNotAllowed;
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> flipCamera() async {
    if (_cameraOn) await _camera?.flip();
  }

  // Telegram announces video in the join payload, so adding the camera to a
  // voice chat we already joined means joining again with a new payload.
  Future<void> _rejoinWithVideo(int callId) async {
    final chatId = _chatId;
    final muted = _muted;
    final title = _title;
    final old = _session;
    _session = null;
    try {
      await _gateway.leave(callId);
    } on Object {
      // Telegram drops the old connection by itself.
    }
    await _stopScreen();
    if (old != null) await old.stop();
    await _frameSub?.cancel();
    await _connectedSub?.cancel();
    await _levelSub?.cancel();
    await _eventSub?.cancel();
    _ticker?.cancel();
    _phase = GroupCallPhase.connecting;
    _people.clear();
    _channelsKey = '';
    _notify();
    GroupSession session;
    try {
      session = await _engine.start(mode: GroupMode.video);
    } on Object {
      _notice = GroupCallNotice.engineFailed;
      await _reset();
      return;
    }
    _session = session;
    _connectedSub = session.connected.listen(_onConnected);
    _levelSub = session.levels.listen(_onLevel);
    _frameSub = session.frames.listen(_onFrame);
    _eventSub = _gateway.events.listen(_onEvent);
    session.setCameraEnabled(true);
    final cameraOk = await _startCamera(session);
    if (!cameraOk) session.setCameraEnabled(false);
    try {
      final payload = await session.emitJoin();
      final answer = await _gateway.join(
        callId,
        audioSource: payload.audioSsrc,
        payload: payload.json,
        muted: muted,
        video: cameraOk,
      );
      if (_session != session) return;
      session.setJoinResponse(answer);
      session.setMuted(muted);
      _videoAnnounced = cameraOk;
      _cameraOn = cameraOk;
      _title = title;
      _chatId = chatId;
      unawaited(_gateway.loadParticipants(callId).catchError((Object _) {}));
    } on Object {
      _notice = GroupCallNotice.joinFailed;
      await leave();
    }
  }

  Future<void> toggleScreen({int window = 0, bool audio = false}) async {
    final id = _callId;
    if (id == null || !canShareScreen || _busy) return;
    _busy = true;
    try {
      if (_screenSession != null) {
        await _stopScreen();
        try {
          await _gateway.endScreen(id);
        } on Object {
          // Ended on our side already.
        }
      } else {
        await _startScreen(id, window, audio);
      }
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> _startScreen(int callId, int window, bool audio) async {
    GroupSession? session;
    try {
      session = await _engine.start(
        mode: audio && _screen.native
            ? GroupMode.screenAudio
            : GroupMode.screen,
      );
      _screenSession = session;
      final ok = _screen.native
          ? session.grabScreen(window: window)
          : await _screen.start(
              (f) => session?.pushScreen(f.rgba, f.stride, f.width, f.height),
            );
      if (!ok) throw StateError('screen capture refused');
      final payload = await session.emitJoin();
      final answer = await _gateway.startScreen(
        callId,
        audioSource: payload.audioSsrc,
        payload: payload.json,
      );
      session.setJoinResponse(answer);
    } on Object {
      _notice = GroupCallNotice.screenFailed;
      await _stopScreen();
    }
  }

  Future<void> _stopScreen() async {
    final s = _screenSession;
    _screenSession = null;
    await _screen.stop();
    if (s != null) await s.stop();
  }

  void _onConnected(bool connected) {
    if (connected && _phase == GroupCallPhase.connecting) {
      _phase = GroupCallPhase.connected;
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        _seconds++;
        _notify();
      });
    } else if (!connected && _phase == GroupCallPhase.connected) {
      _phase = GroupCallPhase.connecting;
    }
    _notify();
  }

  void _onLevel(GroupLevel level) {
    var changed = false;
    for (final p in _people.values.toList()) {
      if (p.audioSource == level.ssrc && p.speaking != level.speaking) {
        _people[p.key] = p.copyWith(speaking: level.speaking);
        changed = true;
      }
    }
    if (changed) _notify();
  }

  void _onEvent(GroupCallEvent e) {
    if (e is! GroupParticipantChanged || e.groupCallId != _callId) return;
    final old = _people[e.participant.key];
    if (e.left) {
      if (old != null) {
        _people.remove(e.participant.key);
        if (old.audioSource != 0) _session?.removeSsrc(old.audioSource);
      }
    } else {
      // Keep the engine's live "speaking" when Telegram repeats a state.
      _people[e.participant.key] = old == null
          ? e.participant
          : e.participant.copyWith(
              speaking: e.participant.speaking || old.speaking,
            );
      if (e.participant.isMe) {
        // Telegram is the authority on whether we may speak.
        if (e.participant.muted != _muted && e.participant.muted) {
          _muted = true;
          _session?.setMuted(true);
        }
      }
    }
    _syncChannels();
    _notify();
  }

  Future<void> toggleMute() async {
    final id = _callId;
    final session = _session;
    if (id == null || session == null) return;
    final next = !_muted;
    _muted = next;
    session.setMuted(next);
    _notify();
    try {
      await _gateway.setMyMuted(id, next);
    } on Object {
      _muted = !next;
      session.setMuted(!next);
      _notice = GroupCallNotice.cannotUnmute;
      _notify();
    }
  }

  Future<void> toggleSpeaker() async {
    _speaker = !_speaker;
    await _platform.setSpeaker(_speaker);
    _notify();
  }

  Future<void> leave() async {
    final id = _callId;
    final session = _session;
    _session = null;
    await _stopScreen();
    await _camera?.stop();
    if (id != null) {
      try {
        await _gateway.leave(id);
      } on Object {
        // Telegram drops us after a while anyway.
      }
    }
    if (session != null) await session.stop();
    await _reset();
  }

  Future<void> _reset() async {
    _ticker?.cancel();
    _ticker = null;
    await _eventSub?.cancel();
    await _connectedSub?.cancel();
    await _levelSub?.cancel();
    await _frameSub?.cancel();
    _eventSub = _connectedSub = null;
    _levelSub = null;
    _frameSub = null;
    _cameraOn = false;
    _videoAnnounced = false;
    for (final n in _frames.values) {
      n.dispose();
    }
    _frames.clear();
    if (_phase != GroupCallPhase.idle) await _platform.end();
    _phase = GroupCallPhase.idle;
    _callId = null;
    _chatId = 0;
    _people.clear();
    _notify();
  }

  int get chatId => _chatId;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    unawaited(_eventSub?.cancel());
    unawaited(_connectedSub?.cancel());
    unawaited(_levelSub?.cancel());
    unawaited(_frameSub?.cancel());
    unawaited(_camera?.stop());
    unawaited(_stopScreen());
    final s = _session;
    if (s != null) unawaited(s.stop());
    super.dispose();
  }
}
