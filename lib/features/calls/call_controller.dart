import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleState, Widget, WidgetsBinding;

import '../../data/io/call_engine.dart';
import '../../data/io/camera_feeder.dart';
import '../../data/io/call_platform.dart';
import '../../data/io/system_notifier.dart';
import '../../domain/calls/call_config.dart';
import '../../domain/calls/call_gateway.dart';
import '../../domain/calls/call_models.dart';
import 'group_call_controller.dart';
import 'self_view.dart';

enum CallNotice {
  microphoneDenied,
  startFailed,
  noCommonVersion,
  engineFailed,
  cameraDenied,
}

/// One call at a time: glues Telegram's signalling ([CallGateway]) to the
/// audio engine ([CallEngine]) and to the phone ([CallPlatform]).
class CallController extends ChangeNotifier {
  CallController({
    required CallGateway gateway,
    required CallEngine engine,
    required CallPlatform platform,
    CameraFeeder? camera,
    this.notifier,
    this.group,
    this.endedLinger = const Duration(seconds: 2),
  }) : _gateway = gateway,
       _engine = engine,
       _platform = platform,
       _camera = camera {
    _sub = gateway.events.listen(_onEvent);
  }

  final CallGateway _gateway;
  final CallEngine _engine;
  final CallPlatform _platform;
  final CameraFeeder? _camera;

  /// Rings through a system notification when the app is not in front.
  final SystemNotifier? notifier;
  static const _ringId = 0x43414c4c;

  void _ring(CallInfo call) {
    final n = notifier;
    if (n == null || call.phase != CallPhase.ringingIn) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) return;
    unawaited(n.show(id: _ringId, title: _peerName, body: '📞', call: true));
  }

  /// Voice chats of groups and channels; null when this build has none.
  final GroupCallController? group;
  final Duration endedLinger;
  StreamSubscription<CallEvent>? _sub;

  CallInfo? _call;
  String _peerName = '';
  CallSession? _session;
  StreamSubscription<EngineState>? _stateSub;
  StreamSubscription<Uint8List>? _signalSub;
  final _earlySignaling = <Uint8List>[];
  Timer? _ticker;
  Timer? _linger;
  int _seconds = 0;
  bool _muted = false;
  bool _speaker = false;
  bool _active = false;
  bool _engineStarting = false;
  CallNotice? _notice;
  bool _disposed = false;
  bool _cameraOn = false;
  int _remoteVideo = 0;
  StreamSubscription<RemoteFrame>? _frameSub;
  StreamSubscription<int>? _remoteSub;

  /// The newest picture from the other side (video calls).
  final ValueNotifier<RemoteFrame?> remoteFrame = ValueNotifier<RemoteFrame?>(
    null,
  );

  bool get cameraOn => _cameraOn;
  bool get remoteVideoOn => _remoteVideo == 2;
  bool get canSendVideo => _camera?.supported ?? false;
  Widget? get cameraPreview {
    final camera = _camera;
    if (!_cameraOn || camera == null) return null;
    if (!camera.native) return camera.preview();
    final session = _session;
    return session is VideoCallSession
        ? NativeSelfView(fetch: session.previewFrame)
        : null;
  }

  bool get supported => _engine.available;
  CallInfo? get call => _call;
  String get peerName => _peerName;
  bool get muted => _muted;
  bool get speaker => _speaker;
  int get seconds => _seconds;
  CallNotice? get notice => _notice;

  /// True while a call (or its "ended" card) should be on screen.
  bool get visible => _call != null;

  void clearNotice() {
    _notice = null;
    _notify();
  }

  // ------------------------------------------------------------ actions

  /// Starts a call to [userId]. Does nothing if one is already going on.
  Future<void> start(int userId, {bool video = false}) async {
    if (_call != null || !_engine.available) return;
    final protocol = _engine.protocol;
    if (protocol == null) return;
    if (!await _platform.ensureMicrophone()) {
      _notice = CallNotice.microphoneDenied;
      _notify();
      return;
    }
    try {
      _peerName = await _gateway.userName(userId);
      final id = await _gateway.create(userId, protocol, video: video);
      _beginCall(
        CallInfo(
          id: id,
          userId: userId,
          isOutgoing: true,
          isVideo: video,
          phase: CallPhase.ringingOut,
        ),
      );
    } on Object {
      _notice = CallNotice.startFailed;
      _notify();
    }
  }

  Future<void> accept() async {
    final call = _call;
    final protocol = _engine.protocol;
    if (call == null || call.phase != CallPhase.ringingIn || protocol == null) {
      return;
    }
    if (!await _platform.ensureMicrophone()) {
      _notice = CallNotice.microphoneDenied;
      await decline();
      return;
    }
    try {
      await _gateway.accept(call.id, protocol);
      _set(_copy(call, CallPhase.connecting));
      await _platform.begin(_peerName);
    } on Object {
      _notice = CallNotice.startFailed;
      _finish(CallEnd.failed);
    }
  }

  /// Declines a ringing call, cancels one we started, or hangs up.
  Future<void> decline() async {
    final call = _call;
    if (call == null || call.phase == CallPhase.ended) return;
    final duration = _active ? _seconds : 0;
    try {
      await _gateway.discard(call.id, disconnected: false, duration: duration);
    } on Object {
      // Telegram will still tell us the final state; end locally anyway.
    }
    _finish(
      call.phase == CallPhase.ringingIn ? CallEnd.declined : CallEnd.hungUp,
    );
  }

  Future<void> _setCamera(bool on) async {
    final camera = _camera;
    final session = _session;
    if (camera == null || session is! VideoCallSession) return;
    final video = session;
    if (on) {
      final ok = camera.native
          ? video.grabCamera()
          : await camera.start(video.pushFrame);
      if (!ok) {
        _notice = CallNotice.cameraDenied;
        _cameraOn = false;
        _notify();
        return;
      }
      video.setVideoEnabled(true);
      _cameraOn = true;
    } else {
      video.setVideoEnabled(false);
      if (camera.native) video.stopGrabCamera();
      await camera.stop();
      _cameraOn = false;
    }
    _notify();
  }

  Future<void> toggleCamera() => _setCamera(!_cameraOn);

  Future<void> flipCamera() async {
    if (_cameraOn) {
      await _camera?.flip();
      _notify();
    }
  }

  void toggleMute() {
    _muted = !_muted;
    _session?.setMuted(_muted);
    _notify();
  }

  Future<void> toggleSpeaker() async {
    _speaker = !_speaker;
    await _platform.setSpeaker(_speaker);
    _notify();
  }

  /// Closes the "call ended" card at once.
  void dismiss() {
    if (_call?.phase == CallPhase.ended) _clear();
  }

  // ------------------------------------------------------------- events

  void _onEvent(CallEvent event) {
    switch (event) {
      case CallUpdated(:final call):
        unawaited(_onCall(call));
      case CallSignaling(:final callId, :final data):
        if (_call?.id != callId) return;
        final session = _session;
        if (session != null) {
          session.receiveSignaling(data);
        } else {
          _earlySignaling.add(data);
        }
    }
  }

  Future<void> _onCall(CallInfo update) async {
    final current = _call;
    if (current == null) {
      if (update.phase == CallPhase.ringingIn && _engine.available) {
        _peerName = await _gateway.userName(update.userId);
        if (_call == null && !_disposed) {
          _beginCall(update);
          unawaited(_platform.ensureMicrophone());
        }
      }
      return;
    }
    if (current.id != update.id) {
      // A second call while we are busy: tell Telegram we cannot take it.
      if (update.phase == CallPhase.ringingIn) {
        try {
          await _gateway.discard(update.id, disconnected: false, duration: 0);
        } on Object {
          // best effort
        }
      }
      return;
    }
    if (update.phase == CallPhase.ended) {
      _finish(update.end ?? CallEnd.hungUp);
      return;
    }
    // Keep our own "connecting" / "active" knowledge when Telegram repeats a state.
    final phase = _active ? CallPhase.active : update.phase;
    _set(
      CallInfo(
        id: update.id,
        userId: update.userId,
        isOutgoing: update.isOutgoing,
        isVideo: update.isVideo,
        phase: phase,
        ready: update.ready ?? current.ready,
      ),
    );
    final ready = update.ready;
    if (ready != null && _session == null && !_engineStarting) {
      await _startEngine(update, ready);
    }
  }

  Future<void> _startEngine(CallInfo call, CallReady ready) async {
    final local = _engine.protocol;
    if (local == null) return;
    final config = buildEngineConfig(
      ready,
      outgoing: call.isOutgoing,
      localVersions: local.versions,
      localMaxLayer: local.maxLayer,
      video: call.isVideo,
    );
    if (config == null) {
      _notice = CallNotice.noCommonVersion;
      await _hangUpWithError();
      return;
    }
    _engineStarting = true;
    try {
      await _platform.begin(_peerName);
      final session = await _engine.start(config);
      if (_call?.id != call.id) {
        // The call ended while the engine was starting.
        await session.stop();
        return;
      }
      _session = session;
      _stateSub = session.states.listen(_onEngineState);
      _signalSub = session.signaling.listen((bytes) {
        final id = _call?.id;
        if (id != null) unawaited(_sendSignaling(id, bytes));
      });
      session.setMuted(_muted);
      if (session is VideoCallSession) {
        final video = session;
        _frameSub = video.remoteFrames.listen((f) => remoteFrame.value = f);
        _remoteSub = video.remoteVideoState.listen((s) {
          _remoteVideo = s;
          _notify();
        });
        if (call.isVideo) unawaited(_setCamera(true));
      }
      for (final data in _earlySignaling) {
        session.receiveSignaling(data);
      }
      _earlySignaling.clear();
    } on Object {
      _notice = CallNotice.engineFailed;
      await _hangUpWithError();
    } finally {
      _engineStarting = false;
    }
  }

  Future<void> _sendSignaling(int id, Uint8List data) async {
    try {
      await _gateway.sendSignaling(id, data);
    } on Object {
      // a lost packet is retransmitted by the engine
    }
  }

  void _onEngineState(EngineState state) {
    final call = _call;
    if (call == null) return;
    switch (state) {
      case EngineState.established:
        if (!_active) {
          _active = true;
          _seconds = 0;
          _ticker?.cancel();
          _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
            _seconds++;
            _notify();
          });
        }
        _set(_copy(call, CallPhase.active));
      case EngineState.failed:
        _notice = CallNotice.engineFailed;
        unawaited(_hangUpWithError());
      case EngineState.starting:
      case EngineState.reconnecting:
        break;
    }
  }

  Future<void> _hangUpWithError() async {
    final call = _call;
    if (call == null) return;
    try {
      await _gateway.discard(
        call.id,
        disconnected: true,
        duration: _active ? _seconds : 0,
      );
    } on Object {
      // best effort
    }
    _finish(CallEnd.failed);
  }

  // -------------------------------------------------------------- state

  void _beginCall(CallInfo call) {
    _muted = false;
    _speaker = false;
    _active = false;
    _seconds = 0;
    _linger?.cancel();
    _set(call);
    _ring(call);
  }

  CallInfo _copy(CallInfo c, CallPhase phase) => CallInfo(
    id: c.id,
    userId: c.userId,
    isOutgoing: c.isOutgoing,
    isVideo: c.isVideo,
    phase: phase,
    ready: c.ready,
  );

  void _set(CallInfo call) {
    if (call.phase != CallPhase.ringingIn) unawaited(notifier?.cancel(_ringId));
    _call = call;
    _notify();
  }

  void _finish(CallEnd end) {
    final call = _call;
    if (call == null || call.phase == CallPhase.ended) return;
    unawaited(notifier?.cancel(_ringId));
    _ticker?.cancel();
    _ticker = null;
    final session = _session;
    _session = null;
    unawaited(_stateSub?.cancel());
    unawaited(_signalSub?.cancel());
    unawaited(_frameSub?.cancel());
    unawaited(_remoteSub?.cancel());
    _stateSub = null;
    _signalSub = null;
    _frameSub = null;
    _remoteSub = null;
    if (_cameraOn) unawaited(_camera?.stop());
    _cameraOn = false;
    _remoteVideo = 0;
    remoteFrame.value = null;
    _earlySignaling.clear();
    if (session != null) unawaited(session.stop());
    unawaited(_platform.end());
    _active = false;
    _engineStarting = false;
    _set(
      CallInfo(
        id: call.id,
        userId: call.userId,
        isOutgoing: call.isOutgoing,
        isVideo: call.isVideo,
        phase: CallPhase.ended,
        end: end,
      ),
    );
    _linger?.cancel();
    _linger = Timer(endedLinger, _clear);
  }

  void _clear() {
    _linger?.cancel();
    _call = null;
    _peerName = '';
    _seconds = 0;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    _linger?.cancel();
    unawaited(_sub?.cancel());
    unawaited(_stateSub?.cancel());
    unawaited(_signalSub?.cancel());
    unawaited(_frameSub?.cancel());
    unawaited(_remoteSub?.cancel());
    if (_cameraOn) unawaited(_camera?.stop());
    final session = _session;
    if (session != null) {
      unawaited(session.stop());
      unawaited(_platform.end());
    }
    remoteFrame.dispose();
    group?.dispose();
    super.dispose();
  }
}
