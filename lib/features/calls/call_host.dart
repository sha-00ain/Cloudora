import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/calls/call_models.dart';
import '../../l10n/app_localizations.dart';
import 'call_controller.dart';
import 'group_call_screen.dart';

/// Puts the call screen above the whole app while a call is going on, and
/// shows one-line notices (microphone refused ...).
class CallHost extends StatelessWidget {
  const CallHost({required this.controller, required this.child, super.key});

  final CallController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final group = controller.group;
    return ListenableBuilder(
      listenable: group == null
          ? controller
          : Listenable.merge([controller, group]),
      builder: (context, _) {
        final call = controller.call;
        return Stack(
          children: [
            child,
            if (call != null)
              Positioned.fill(
                child: _CallScreen(controller: controller, call: call),
              )
            else if (group != null && group.visible)
              Positioned.fill(child: GroupCallScreen(controller: group)),
            if (call == null && controller.notice != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: 24,
                child: _NoticeBar(controller: controller),
              ),
          ],
        );
      },
    );
  }
}

class _NoticeBar extends StatelessWidget {
  const _NoticeBar({required this.controller});
  final CallController controller;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = switch (controller.notice!) {
      CallNotice.microphoneDenied => l.callNoticeMic,
      CallNotice.startFailed => l.callNoticeStart,
      CallNotice.noCommonVersion => l.callNoticeVersion,
      CallNotice.engineFailed => l.callNoticeEngine,
      CallNotice.cameraDenied => l.callNoticeCamera,
    };
    return Directionality(
      textDirection: Directionality.of(context),
      child: Material(
        key: const Key('call-notice'),
        color: Theme.of(context).colorScheme.inverseSurface,
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          title: Text(
            text,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onInverseSurface,
            ),
          ),
          trailing: IconButton(
            key: const Key('call-notice-close'),
            icon: Icon(
              Icons.close,
              color: Theme.of(context).colorScheme.onInverseSurface,
            ),
            onPressed: controller.clearNotice,
          ),
        ),
      ),
    );
  }
}

class _CallScreen extends StatefulWidget {
  const _CallScreen({required this.controller, required this.call});
  final CallController controller;
  final CallInfo call;

  @override
  State<_CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<_CallScreen> {
  Timer? _ring;

  @override
  void initState() {
    super.initState();
    _syncRing();
  }

  @override
  void didUpdateWidget(_CallScreen old) {
    super.didUpdateWidget(old);
    _syncRing();
  }

  // A vibration pulse while somebody is calling; no ringtone is bundled.
  void _syncRing() {
    final ringing = widget.call.phase == CallPhase.ringingIn;
    if (ringing && _ring == null) {
      _ring = Timer.periodic(
        const Duration(seconds: 1),
        (_) => unawaited(HapticFeedback.heavyImpact()),
      );
    } else if (!ringing) {
      _ring?.cancel();
      _ring = null;
    }
  }

  @override
  void dispose() {
    _ring?.cancel();
    super.dispose();
  }

  static String _clock(int s) {
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final r = (s % 60).toString().padLeft(2, '0');
    return '$m:$r';
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = widget.controller;
    final call = widget.call;
    final scheme = Theme.of(context).colorScheme;
    final name = c.peerName.isEmpty ? '#${call.userId}' : c.peerName;
    final status = switch (call.phase) {
      CallPhase.ringingIn => l.callIncoming,
      CallPhase.ringingOut => l.callOutgoing,
      CallPhase.connecting => l.callConnecting,
      CallPhase.active => _clock(c.seconds),
      CallPhase.ended => switch (call.end) {
        CallEnd.declined || CallEnd.busy => l.callDeclined,
        CallEnd.missed => l.callMissedLabel,
        CallEnd.failed || CallEnd.disconnected => l.callFailedLabel,
        _ => l.callEnded,
      },
    };
    final emojis = call.ready?.emojis ?? const <String>[];
    final showControls =
        call.phase == CallPhase.active || call.phase == CallPhase.connecting;
    final inVideo =
        call.isVideo &&
        (call.phase == CallPhase.active || call.phase == CallPhase.connecting);
    return Material(
      key: const Key('call-screen'),
      color: inVideo ? Colors.black : scheme.surface,
      child: Stack(
        children: [
          if (inVideo) Positioned.fill(child: _RemoteVideo(controller: c)),
          if (inVideo && c.cameraPreview != null)
            Positioned(
              top: 48,
              right: 16,
              width: 104,
              height: 148,
              child: ClipRRect(
                key: const Key('call-self-view'),
                borderRadius: BorderRadius.circular(14),
                child: c.cameraPreview!,
              ),
            ),
          _callBody(
            context,
            l,
            c,
            call,
            scheme,
            name,
            status,
            emojis,
            showControls,
            inVideo,
          ),
        ],
      ),
    );
  }

  Widget _callBody(
    BuildContext context,
    AppLocalizations l,
    CallController c,
    CallInfo call,
    ColorScheme scheme,
    String name,
    String status,
    List<String> emojis,
    bool showControls,
    bool inVideo,
  ) {
    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              CircleAvatar(
                radius: 56,
                backgroundColor: scheme.primaryContainer,
                child: Text(
                  name.characters.first.toUpperCase(),
                  style: Theme.of(context).textTheme.displayMedium?.copyWith(
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                name,
                key: const Key('call-name'),
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                status,
                key: const Key('call-status'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (emojis.isNotEmpty && call.phase != CallPhase.ended) ...[
                const SizedBox(height: 24),
                Text(
                  emojis.join(' '),
                  key: const Key('call-emojis'),
                  style: const TextStyle(fontSize: 32),
                ),
                const SizedBox(height: 8),
                Text(
                  l.callEmojiNote(name),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const Spacer(),
              if (showControls)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _RoundButton(
                      key: const Key('call-mute'),
                      icon: c.muted ? Icons.mic_off : Icons.mic,
                      label: c.muted ? l.callUnmute : l.callMute,
                      selected: c.muted,
                      onTap: c.toggleMute,
                    ),
                    if (call.isVideo && c.canSendVideo)
                      _RoundButton(
                        key: const Key('call-camera'),
                        icon: c.cameraOn ? Icons.videocam : Icons.videocam_off,
                        label: c.cameraOn ? l.callCameraOff : l.callCameraOn,
                        selected: !c.cameraOn,
                        onTap: () => unawaited(c.toggleCamera()),
                      ),
                    if (call.isVideo && c.cameraOn)
                      _RoundButton(
                        key: const Key('call-flip'),
                        icon: Icons.cameraswitch,
                        label: l.callFlip,
                        onTap: () => unawaited(c.flipCamera()),
                      ),
                    _RoundButton(
                      key: const Key('call-speaker'),
                      icon: c.speaker ? Icons.volume_up : Icons.hearing,
                      label: c.speaker ? l.callSpeakerOff : l.callSpeakerOn,
                      selected: c.speaker,
                      onTap: () => unawaited(c.toggleSpeaker()),
                    ),
                  ],
                ),
              const SizedBox(height: 24),
              if (call.phase == CallPhase.ringingIn)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _RoundButton(
                      key: const Key('call-decline'),
                      icon: Icons.call_end,
                      label: l.callDecline,
                      color: scheme.error,
                      onTap: () => unawaited(c.decline()),
                    ),
                    _RoundButton(
                      key: const Key('call-accept'),
                      icon: Icons.call,
                      label: l.callAccept,
                      color: Colors.green,
                      onTap: () => unawaited(c.accept()),
                    ),
                  ],
                )
              else if (call.phase == CallPhase.ended)
                TextButton(
                  key: const Key('call-close'),
                  onPressed: c.dismiss,
                  child: Text(
                    MaterialLocalizations.of(context).closeButtonLabel,
                  ),
                )
              else
                _RoundButton(
                  key: const Key('call-hangup'),
                  icon: Icons.call_end,
                  label: l.callHangUp,
                  color: scheme.error,
                  onTap: () => unawaited(c.decline()),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The other side's camera: each picture arrives as raw RGBA pixels.
class _RemoteVideo extends StatefulWidget {
  const _RemoteVideo({required this.controller});
  final CallController controller;

  @override
  State<_RemoteVideo> createState() => _RemoteVideoState();
}

class _RemoteVideoState extends State<_RemoteVideo> {
  ui.Image? _image;
  var _decoding = false;

  @override
  void initState() {
    super.initState();
    widget.controller.remoteFrame.addListener(_onFrame);
  }

  @override
  void dispose() {
    widget.controller.remoteFrame.removeListener(_onFrame);
    _image?.dispose();
    super.dispose();
  }

  void _onFrame() {
    final f = widget.controller.remoteFrame.value;
    if (f == null || _decoding) return;
    _decoding = true;
    ui.decodeImageFromPixels(
      f.rgba,
      f.width,
      f.height,
      ui.PixelFormat.rgba8888,
      (img) {
        _decoding = false;
        if (!mounted) {
          img.dispose();
          return;
        }
        final old = _image;
        setState(() => _image = img);
        old?.dispose();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final img = _image;
    if (img == null ||
        !widget.controller.remoteVideoOn &&
            widget.controller.remoteFrame.value == null) {
      return const ColoredBox(color: Colors.black);
    }
    return RawImage(
      key: const Key('call-remote-video'),
      image: img,
      fit: BoxFit.cover,
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.selected = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background =
        color ?? (selected ? scheme.primary : scheme.surfaceContainerHighest);
    final foreground = color != null
        ? Colors.white
        : (selected ? scheme.onPrimary : scheme.onSurface);
    return Semantics(
      button: true,
      label: label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: background,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Icon(icon, color: foreground, size: 30),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(label, style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
    );
  }
}
