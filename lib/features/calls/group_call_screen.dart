import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../data/io/call_engine.dart' show RemoteFrame;
import '../../data/io/group_call_engine.dart' show ShareWindow;
import '../../domain/calls/group_call.dart';
import '../../l10n/app_localizations.dart';
import 'group_call_controller.dart';

/// The voice chat: who is in it, who is speaking, mute, speaker, leave.
class GroupCallScreen extends StatelessWidget {
  const GroupCallScreen({required this.controller, super.key});

  final GroupCallController controller;

  static String _clock(int s) {
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final r = (s % 60).toString().padLeft(2, '0');
    return '$m:$r';
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final c = controller;
    final people = c.participants;
    final status = c.phase == GroupCallPhase.connected
        ? _clock(c.seconds)
        : l.callConnecting;
    return Material(
      key: const Key('group-call-screen'),
      color: scheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                children: [
                  Text(
                    c.title.isEmpty ? l.groupCallTitle : c.title,
                    key: const Key('group-call-title'),
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$status · ${l.groupCallMembers(people.length)}',
                    key: const Key('group-call-status'),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            if (c.videoTiles.isNotEmpty ||
                (c.cameraOn && c.cameraPreview != null))
              SizedBox(
                height: 170,
                child: ListView(
                  key: const Key('group-video-tiles'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    if (c.cameraOn && c.cameraPreview != null)
                      Padding(
                        padding: const EdgeInsets.all(4),
                        child: AspectRatio(
                          aspectRatio: 3 / 4,
                          child: ClipRRect(
                            key: const Key('group-self-view'),
                            borderRadius: BorderRadius.circular(12),
                            child: c.cameraPreview,
                          ),
                        ),
                      ),
                    for (final t in c.videoTiles)
                      _VideoTile(
                        key: Key('group-video-${t.endpoint}'),
                        frames: c.frameOf(t.endpoint),
                        label: t.screen
                            ? l.groupCallSharing(t.person.name)
                            : t.person.name,
                        wide: t.screen,
                      ),
                  ],
                ),
              ),
            Expanded(
              child: people.isEmpty
                  ? Center(child: Text(l.groupCallAlone))
                  : ListView.builder(
                      itemCount: people.length,
                      itemBuilder: (context, i) =>
                          _PersonTile(person: people[i]),
                    ),
            ),
            if (c.notice != null)
              MaterialBanner(
                content: Text(switch (c.notice!) {
                  GroupCallNotice.microphoneDenied => l.callNoticeMic,
                  GroupCallNotice.joinFailed => l.groupCallJoinFailed,
                  GroupCallNotice.engineFailed => l.callNoticeEngine,
                  GroupCallNotice.cannotUnmute => l.groupCallCannotUnmute,
                  GroupCallNotice.cameraDenied => l.callNoticeCamera,
                  GroupCallNotice.screenFailed => l.groupCallScreenFailed,
                  GroupCallNotice.videoNotAllowed => l.groupCallVideoNotAllowed,
                }),
                actions: [
                  TextButton(onPressed: c.clearNotice, child: Text(l.linkDone)),
                ],
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _Round(
                    key: const Key('group-call-mute'),
                    icon: c.muted ? Icons.mic_off : Icons.mic,
                    label: c.muted ? l.callUnmute : l.callMute,
                    selected: !c.muted,
                    onTap: () => unawaited(c.toggleMute()),
                  ),
                  _Round(
                    key: const Key('group-call-speaker'),
                    icon: c.speaker ? Icons.volume_up : Icons.hearing,
                    label: c.speaker ? l.callSpeakerOff : l.callSpeakerOn,
                    selected: c.speaker,
                    onTap: () => unawaited(c.toggleSpeaker()),
                  ),
                  if (c.canCamera)
                    _Round(
                      key: const Key('group-call-camera'),
                      icon: c.cameraOn ? Icons.videocam : Icons.videocam_off,
                      label: c.cameraOn ? l.callCameraOff : l.callCameraOn,
                      selected: c.cameraOn,
                      onTap: () => unawaited(c.toggleCamera()),
                    ),
                  if (c.canShareScreen)
                    _Round(
                      key: const Key('group-call-screen-share'),
                      icon: c.sharingScreen
                          ? Icons.stop_screen_share
                          : Icons.screen_share,
                      label: c.sharingScreen
                          ? l.groupCallShareStop
                          : l.groupCallShare,
                      selected: c.sharingScreen,
                      onTap: () => unawaited(_toggleShare(context, c)),
                    ),
                  _Round(
                    key: const Key('group-call-leave'),
                    icon: Icons.call_end,
                    label: l.groupCallLeave,
                    color: scheme.error,
                    onTap: () => unawaited(c.leave()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One participant's camera or screen.
/// Starts or stops sharing. On Windows the person first picks the whole
/// screen or one window.
Future<void> _toggleShare(BuildContext context, GroupCallController c) async {
  if (c.sharingScreen) return c.toggleScreen();
  if (!c.canShareSystemAudio) return c.toggleScreen();
  final l = AppLocalizations.of(context);
  final windows = c.shareWindows;
  final picked = await showDialog<({int window, bool audio})>(
    context: context,
    builder: (ctx) {
      var audio = false;
      return StatefulBuilder(
        builder: (ctx, setState) => SimpleDialog(
          title: Text(l.groupCallSharePick),
          children: [
            CheckboxListTile(
              key: const Key('group-share-audio'),
              value: audio,
              title: Text(l.groupCallShareAudio),
              onChanged: (v) => setState(() => audio = v ?? false),
            ),
            SimpleDialogOption(
              key: const Key('group-share-screen'),
              onPressed: () => Navigator.pop(ctx, (window: 0, audio: audio)),
              child: Text(l.groupCallShareWhole),
            ),
            for (final ShareWindow w in windows)
              SimpleDialogOption(
                key: Key('group-share-window-${w.id}'),
                onPressed: () =>
                    Navigator.pop(ctx, (window: w.id, audio: audio)),
                child: Text(
                  w.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      );
    },
  );
  if (picked == null) return;
  await c.toggleScreen(window: picked.window, audio: picked.audio);
}

class _VideoTile extends StatefulWidget {
  const _VideoTile({
    required this.frames,
    required this.label,
    required this.wide,
    super.key,
  });

  final ValueListenable<RemoteFrame?> frames;
  final String label;
  final bool wide;

  @override
  State<_VideoTile> createState() => _VideoTileState();
}

class _VideoTileState extends State<_VideoTile> {
  ui.Image? _image;
  var _decoding = false;

  @override
  void initState() {
    super.initState();
    widget.frames.addListener(_onFrame);
    _onFrame();
  }

  @override
  void dispose() {
    widget.frames.removeListener(_onFrame);
    _image?.dispose();
    super.dispose();
  }

  void _onFrame() {
    final f = widget.frames.value;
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: AspectRatio(
        aspectRatio: widget.wide ? 16 / 9 : 3 / 4,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Colors.black),
              if (img != null)
                RawImage(
                  image: img,
                  fit: widget.wide ? BoxFit.contain : BoxFit.cover,
                ),
              Positioned(
                left: 6,
                right: 6,
                bottom: 4,
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    shadows: [Shadow(blurRadius: 3)],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonTile extends StatelessWidget {
  const _PersonTile({required this.person});

  final GroupParticipant person;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final name = person.name.isEmpty ? '…' : person.name;
    return ListTile(
      key: Key('group-person-${person.key}'),
      leading: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: person.speaking ? Colors.green : Colors.transparent,
            width: 3,
          ),
        ),
        child: CircleAvatar(
          backgroundColor: scheme.primaryContainer,
          child: Text(
            name.characters.first.toUpperCase(),
            style: TextStyle(color: scheme.onPrimaryContainer),
          ),
        ),
      ),
      title: Text(
        person.isMe ? l.groupCallYou(name) : name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Icon(
        person.muted ? Icons.mic_off : Icons.mic,
        color: person.speaking ? Colors.green : scheme.outline,
      ),
    );
  }
}

class _Round extends StatelessWidget {
  const _Round({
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
                padding: const EdgeInsets.all(18),
                child: Icon(icon, color: foreground, size: 28),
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
