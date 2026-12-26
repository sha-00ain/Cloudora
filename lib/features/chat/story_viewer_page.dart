import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import '../files/media_viewers.dart';
import 'download_manager.dart';

/// Full-screen story viewer: progress bars, tap to go back / forward, hold to
/// pause, swipe down to close, reactions, private replies and, for your own
/// stories, the viewer list, delete and "keep on profile".
class StoryViewerPage extends StatefulWidget {
  const StoryViewerPage({
    required this.gateway,
    required this.chat,
    required this.items,
    this.photoSeconds = 6,
    this.ghost = false,
    super.key,
  });

  final ChatGateway gateway;
  final StoryChat chat;
  final List<StoryItem> items;
  final int photoSeconds;

  /// Ghost mode: do not tell the poster the stories were seen.
  final bool ghost;

  static const reactions = ['❤', '👍', '🔥', '😂', '😮', '😢'];

  @override
  State<StoryViewerPage> createState() => _StoryViewerPageState();
}

class _StoryViewerPageState extends State<StoryViewerPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _timer =
      AnimationController(
        vsync: this,
        duration: Duration(seconds: widget.photoSeconds),
      )..addStatusListener((s) {
        if (s == AnimationStatus.completed) _next();
      });
  late List<StoryItem> _items = [...widget.items];
  final _reply = TextEditingController();
  final _replyFocus = FocusNode();
  var _index = 0;
  String? _path;
  var _held = false;
  var _loadToken = 0;
  final _videoProgress = ValueNotifier<double>(0);

  StoryItem get _item => _items[_index];

  @override
  void initState() {
    super.initState();
    _replyFocus.addListener(_syncPause);
    unawaited(_show());
  }

  @override
  void dispose() {
    _timer.dispose();
    _videoProgress.dispose();
    _reply.dispose();
    _replyFocus.dispose();
    super.dispose();
  }

  bool get _paused => _held || _replyFocus.hasFocus;

  void _syncPause() {
    if (_path == null || _item.isVideo) return;
    if (_paused) {
      _timer.stop();
    } else {
      unawaited(_timer.forward());
    }
  }

  Future<void> _show() async {
    final token = ++_loadToken;
    final item = _item;
    _timer.stop();
    _timer.value = 0;
    _videoProgress.value = 0;
    setState(() => _path = null);
    if (!widget.ghost) {
      unawaited(
        widget.gateway
            .markStorySeen(item.chatId, item.id)
            .catchError((Object _) {}),
      );
    }
    String? path;
    try {
      path = await widget.gateway.localPath(item.fileId);
    } on Object {
      path = null;
    }
    if (!mounted || token != _loadToken) return;
    if (path == null) {
      _next();
      return;
    }
    setState(() => _path = path);
    if (!item.isVideo && !_paused) unawaited(_timer.forward());
  }

  void _next() {
    if (!mounted) return;
    if (_index >= _items.length - 1) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _index++);
    unawaited(_show());
  }

  void _previous() {
    if (_index == 0) {
      unawaited(_show());
      return;
    }
    setState(() => _index--);
    unawaited(_show());
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _guard(Future<void> Function() job, {String? ok}) async {
    final l = AppLocalizations.of(context);
    try {
      await job();
      if (ok != null && mounted) _toast(ok);
    } on Object {
      if (mounted) _toast(l.storyActionFailed);
    }
  }

  Future<void> _react(String emoji) async {
    final item = _item;
    final remove = item.myReaction == emoji;
    await _guard(
      () => widget.gateway.reactToStory(
        item.chatId,
        item.id,
        remove ? null : emoji,
      ),
    );
    if (!mounted) return;
    setState(
      () => _items[_index] = _copy(item, myReaction: remove ? '' : emoji),
    );
  }

  Future<void> _sendReply() async {
    final text = _reply.text.trim();
    if (text.isEmpty) return;
    final item = _item;
    final l = AppLocalizations.of(context);
    _reply.clear();
    _replyFocus.unfocus();
    await _guard(
      () => widget.gateway.replyToStory(item.chatId, item.id, text),
      ok: l.storyReplySent,
    );
  }

  Future<void> _delete() async {
    final l = AppLocalizations.of(context);
    final item = _item;
    _timer.stop();
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(l.storyDeleteConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('story-delete-yes'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l.storyDelete),
          ),
        ],
      ),
    );
    if (yes != true) {
      _syncPause();
      return;
    }
    try {
      await widget.gateway.deleteStory(item.chatId, item.id);
    } on Object {
      if (mounted) _toast(l.storyActionFailed);
      return;
    }
    if (!mounted) return;
    _items = [..._items]..removeAt(_index);
    if (_items.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    if (_index >= _items.length) _index = _items.length - 1;
    unawaited(_show());
  }

  Future<void> _pin() async {
    final item = _item;
    final want = !item.pinned;
    await _guard(
      () => widget.gateway.pinStory(item.chatId, item.id, pinned: want),
    );
    if (mounted) setState(() => _items[_index] = _copy(item, pinned: want));
  }

  Future<void> _hide() async {
    final l = AppLocalizations.of(context);
    final nav = Navigator.of(context);
    try {
      await widget.gateway.hideStories(widget.chat.chatId, hidden: true);
    } on Object {
      _toast(l.storyActionFailed);
      return;
    }
    if (mounted) _toast(l.storyHidden);
    nav.pop();
  }

  void _save() {
    final l = AppLocalizations.of(context);
    final item = _item;
    final a = ChatAttachment(
      fileId: item.fileId,
      name: 'story-${item.id}${item.isVideo ? '.mp4' : '.jpg'}',
      size: 0,
      mime: item.isVideo ? 'video/mp4' : 'image/jpeg',
    );
    unawaited(
      DownloadManager.of(
        widget.gateway,
      ).start(a, item.isVideo ? MessageKind.video : MessageKind.photo),
    );
    _toast(l.downloadStarted);
  }

  Future<void> _viewers() async {
    final item = _item;
    _timer.stop();
    final l = AppLocalizations.of(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => FutureBuilder<List<StoryViewer>>(
        future: widget.gateway.storyViewers(item.chatId, item.id),
        builder: (ctx, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 160,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final list = snap.data ?? const <StoryViewer>[];
          if (list.isEmpty) {
            return SizedBox(
              height: 160,
              child: Center(child: Text(l.storyNoViewers)),
            );
          }
          return ListView(
            key: const Key('story-viewers'),
            shrinkWrap: true,
            children: [
              for (final v in list)
                ListTile(
                  key: Key('story-viewer-${v.userId}'),
                  leading: CircleAvatar(
                    child: Text(v.name.isEmpty ? '?' : v.name.characters.first),
                  ),
                  title: Text(v.name),
                  trailing: v.reaction.isEmpty
                      ? null
                      : Text(v.reaction, style: const TextStyle(fontSize: 20)),
                ),
            ],
          );
        },
      ),
    );
    _syncPause();
  }

  static StoryItem _copy(StoryItem s, {String? myReaction, bool? pinned}) =>
      StoryItem(
        id: s.id,
        chatId: s.chatId,
        fileId: s.fileId,
        isVideo: s.isVideo,
        date: s.date,
        caption: s.caption,
        canDelete: s.canDelete,
        canReply: s.canReply,
        canSeeViewers: s.canSeeViewers,
        canPin: s.canPin,
        pinned: pinned ?? s.pinned,
        viewCount: s.viewCount,
        myReaction: myReaction ?? s.myReaction,
      );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final item = _item;
    final path = _path;
    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            if (_replyFocus.hasFocus) {
              _replyFocus.unfocus();
              return;
            }
            final w = MediaQuery.of(context).size.width;
            if (d.localPosition.dx < w / 3) {
              _previous();
            } else {
              _next();
            }
          },
          onLongPressStart: (_) {
            _held = true;
            _timer.stop();
          },
          onLongPressEnd: (_) {
            _held = false;
            _syncPause();
          },
          onVerticalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) > 400) Navigator.of(context).pop();
          },
          child: Stack(
            children: [
              Positioned.fill(
                child: path == null
                    ? const Center(child: CircularProgressIndicator())
                    : item.isVideo
                    ? MediaViewer(
                        key: ValueKey('story-video-${item.id}'),
                        source: path,
                        audio: false,
                        onCompleted: _next,
                        onProgress: (pos, total) {
                          if (total.inMilliseconds > 0) {
                            _videoProgress.value =
                                pos.inMilliseconds / total.inMilliseconds;
                          }
                        },
                      )
                    : Image.file(
                        File(path),
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Center(
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: Colors.white54,
                            size: 48,
                          ),
                        ),
                      ),
              ),
              Positioned(
                top: 0,
                left: 8,
                right: 8,
                child: Column(
                  children: [
                    Row(
                      key: const Key('story-progress'),
                      children: [
                        for (var i = 0; i < _items.length; i++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 6,
                              ),
                              child: i == _index
                                  ? AnimatedBuilder(
                                      animation: item.isVideo
                                          ? _videoProgress
                                          : _timer,
                                      builder: (_, _) =>
                                          LinearProgressIndicator(
                                            value: item.isVideo
                                                ? _videoProgress.value.clamp(
                                                    0.0,
                                                    1.0,
                                                  )
                                                : _timer.value,
                                            minHeight: 3,
                                          ),
                                    )
                                  : LinearProgressIndicator(
                                      value: i <= _index ? 1 : 0,
                                      minHeight: 3,
                                    ),
                            ),
                          ),
                      ],
                    ),
                    Row(
                      children: [
                        IconButton(
                          key: const Key('story-close'),
                          color: Colors.white,
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Expanded(
                          child: Text(
                            widget.chat.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        PopupMenuButton<String>(
                          key: const Key('story-menu'),
                          iconColor: Colors.white,
                          onOpened: _timer.stop,
                          onCanceled: _syncPause,
                          onSelected: (v) {
                            switch (v) {
                              case 'save':
                                _save();
                                _syncPause();
                              case 'pin':
                                unawaited(_pin());
                                _syncPause();
                              case 'hide':
                                unawaited(_hide());
                              case 'delete':
                                unawaited(_delete());
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'save',
                              child: Text(l.storySave),
                            ),
                            if (item.canPin)
                              PopupMenuItem(
                                value: 'pin',
                                child: Text(
                                  item.pinned ? l.storyUnpin : l.storyPin,
                                ),
                              ),
                            if (!item.canDelete)
                              PopupMenuItem(
                                value: 'hide',
                                child: Text(l.storyHide),
                              ),
                            if (item.canDelete)
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(l.storyDelete),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  color: Colors.black54,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (item.caption.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            item.caption,
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                      if (item.canSeeViewers)
                        TextButton.icon(
                          key: const Key('story-viewers-open'),
                          onPressed: _viewers,
                          icon: const Icon(
                            Icons.visibility_outlined,
                            color: Colors.white,
                          ),
                          label: Text(
                            l.storyViews(item.viewCount),
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                      if (item.canReply) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            for (final e in StoryViewerPage.reactions)
                              InkWell(
                                key: Key('story-react-$e'),
                                borderRadius: BorderRadius.circular(20),
                                onTap: () => unawaited(_react(e)),
                                child: Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: item.myReaction == e
                                      ? const BoxDecoration(
                                          color: Colors.white24,
                                          shape: BoxShape.circle,
                                        )
                                      : null,
                                  child: Text(
                                    e,
                                    style: const TextStyle(fontSize: 22),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                key: const Key('story-reply'),
                                controller: _reply,
                                focusNode: _replyFocus,
                                style: const TextStyle(color: Colors.white),
                                decoration: InputDecoration(
                                  hintText: l.storyReplyHint,
                                  hintStyle: const TextStyle(
                                    color: Colors.white70,
                                  ),
                                ),
                                onSubmitted: (_) => unawaited(_sendReply()),
                              ),
                            ),
                            IconButton(
                              key: const Key('story-reply-send'),
                              color: Colors.white,
                              icon: const Icon(Icons.send),
                              onPressed: () => unawaited(_sendReply()),
                            ),
                          ],
                        ),
                      ],
                    ],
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
