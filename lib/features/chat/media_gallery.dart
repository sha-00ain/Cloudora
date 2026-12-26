import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../domain/preview/media_streamer.dart';
import '../../l10n/app_localizations.dart';
import '../files/media_viewers.dart';
import 'chat_media.dart';
import 'download_manager.dart';

/// Full-screen viewer for the photos and videos of a chat, like Telegram's:
/// the picture appears at once (its thumbnail first), swipe or press the
/// left / right arrow keys for the previous / next one, and a strip of small
/// previews at the bottom jumps to any of them.
Future<void> openMediaGallery(
  BuildContext context,
  ChatGateway gateway,
  List<ChatMessage> items,
  int initialIndex,
) => Navigator.of(context).push<void>(
  PageRouteBuilder<void>(
    opaque: true,
    pageBuilder: (_, _, _) => MediaGalleryPage(
      gateway: gateway,
      items: items,
      initialIndex: initialIndex,
    ),
    transitionsBuilder: (_, a, _, child) =>
        FadeTransition(opacity: a, child: child),
  ),
);

class MediaGalleryPage extends StatefulWidget {
  const MediaGalleryPage({
    required this.gateway,
    required this.items,
    required this.initialIndex,
    super.key,
  });

  final ChatGateway gateway;
  final List<ChatMessage> items;
  final int initialIndex;

  @override
  State<MediaGalleryPage> createState() => _MediaGalleryPageState();
}

class _MediaGalleryPageState extends State<MediaGalleryPage> {
  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  final _strip = ScrollController();
  final _focus = FocusNode();
  late int _index = widget.initialIndex;
  bool _autoPlayFirst = true;

  static const _thumb = 56.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _centerStrip(jump: true),
    );
  }

  @override
  void dispose() {
    _pages.dispose();
    _strip.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i < 0 || i >= widget.items.length) return;
    unawaited(
      _pages.animateToPage(
        i,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _centerStrip({bool jump = false}) {
    if (!_strip.hasClients) return;
    final target =
        (_index * (_thumb + 6) -
                _strip.position.viewportDimension / 2 +
                _thumb / 2)
            .clamp(0.0, _strip.position.maxScrollExtent);
    if (jump) {
      _strip.jumpTo(target);
    } else {
      unawaited(
        _strip.animateTo(
          target,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _go(_index - 1);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
      _go(_index + 1);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _download(ChatMessage m) {
    final l = AppLocalizations.of(context);
    final a = m.attachment;
    if (a == null) return;
    unawaited(DownloadManager.of(widget.gateway).start(a, m.kind));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l.downloadStarted)));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final items = widget.items;
    final current = items[_index];
    return Focus(
      autofocus: true,
      focusNode: _focus,
      onKeyEvent: _key,
      child: Scaffold(
        backgroundColor: Colors.black,
        extendBodyBehindAppBar: false,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('${_index + 1} / ${items.length}'),
          actions: [
            IconButton(
              key: const Key('gallery-download'),
              tooltip: l.downloadAction,
              icon: const Icon(Icons.download_outlined),
              onPressed: () => _download(current),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  PageView.builder(
                    key: const Key('gallery-pages'),
                    controller: _pages,
                    itemCount: items.length,
                    onPageChanged: (i) {
                      setState(() {
                        _index = i;
                        _autoPlayFirst = false;
                      });
                      _centerStrip();
                    },
                    itemBuilder: (context, i) => _GalleryPage(
                      key: ValueKey(items[i].id),
                      gateway: widget.gateway,
                      message: items[i],
                      autoPlay: _autoPlayFirst && i == widget.initialIndex,
                    ),
                  ),
                  if (_index > 0)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: _NavButton(
                        key: const Key('gallery-prev'),
                        icon: Icons.chevron_left,
                        onTap: () => _go(_index - 1),
                      ),
                    ),
                  if (_index < items.length - 1)
                    Align(
                      alignment: Alignment.centerRight,
                      child: _NavButton(
                        key: const Key('gallery-next'),
                        icon: Icons.chevron_right,
                        onTap: () => _go(_index + 1),
                      ),
                    ),
                ],
              ),
            ),
            if (items.length > 1)
              SizedBox(
                height: _thumb + 16,
                child: ListView.separated(
                  key: const Key('gallery-strip'),
                  controller: _strip,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.all(8),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, i) {
                    final a = items[i].attachment;
                    final selected = i == _index;
                    return GestureDetector(
                      key: Key('gallery-thumb-$i'),
                      onTap: () => _go(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: _thumb,
                        height: _thumb,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: selected ? Colors.white : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Opacity(
                            opacity: selected ? 1 : 0.6,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (a != null)
                                  ChatImage(
                                    gateway: widget.gateway,
                                    attachment: a,
                                  ),
                                if (items[i].kind == MessageKind.video)
                                  const Center(
                                    child: Icon(
                                      Icons.play_arrow,
                                      color: Colors.white,
                                      size: 22,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.icon, required this.onTap, super.key});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(8),
    child: Material(
      color: Colors.black54,
      shape: const CircleBorder(),
      child: IconButton(
        icon: Icon(icon, color: Colors.white),
        onPressed: onTap,
      ),
    ),
  );
}

class _GalleryPage extends StatefulWidget {
  const _GalleryPage({
    required this.gateway,
    required this.message,
    required this.autoPlay,
    super.key,
  });

  final ChatGateway gateway;
  final ChatMessage message;
  final bool autoPlay;

  @override
  State<_GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<_GalleryPage> {
  String? _fullPath;
  String? _playSource;
  MediaStream? _stream;
  bool _playing = false;
  bool _failed = false;

  ChatAttachment get _a => widget.message.attachment!;
  bool get _video => widget.message.kind == MessageKind.video;

  @override
  void initState() {
    super.initState();
    if (_video) {
      if (widget.autoPlay) unawaited(_play());
    } else {
      unawaited(_loadFull());
    }
  }

  Future<void> _loadFull() async {
    try {
      final p = await widget.gateway.localPath(_a.fileId);
      if (!mounted) return;
      setState(() {
        _fullPath = p;
        _failed = p == null;
      });
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _play() async {
    if (_playing) return;
    setState(() => _playing = true);
    String? source;
    try {
      final pr = await widget.gateway.fileProgress(_a.fileId);
      if (pr.done && pr.path != null) source = pr.path;
    } on Object {
      // Stream instead.
    }
    if (source == null) {
      try {
        _stream = await widget.gateway.openStream(_a);
        source = _stream?.url;
      } on Object {
        source = null;
      }
    }
    if (!mounted) {
      await _stream?.close();
      return;
    }
    setState(() {
      _playSource = source;
      _playing = source != null;
      _failed = source == null;
    });
  }

  @override
  void dispose() {
    final s = _stream;
    if (s != null) {
      final gateway = widget.gateway;
      final id = _a.fileId;
      unawaited(
        s.close().then((_) => DownloadManager.of(gateway).resumeActive(id)),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final src = _playSource;
    if (_video && src != null) {
      return MediaViewer(source: src, audio: false);
    }
    final path = _fullPath;
    final thumb = ChatImage(gateway: widget.gateway, attachment: _a);
    return Stack(
      alignment: Alignment.center,
      children: [
        if (path != null)
          InteractiveViewer(
            maxScale: 5,
            child: Center(
              child: Image.file(
                File(path),
                fit: BoxFit.contain,
                gaplessPlayback: true,
              ),
            ),
          )
        else
          Center(child: thumb),
        if (_video && !_playing)
          IconButton(
            key: const Key('gallery-play'),
            iconSize: 64,
            color: Colors.white,
            icon: const Icon(Icons.play_circle_fill),
            onPressed: _play,
          ),
        if ((!_video && path == null && !_failed) ||
            (_video && _playing && src == null))
          const Positioned(
            bottom: 24,
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        if (_failed)
          Positioned(
            bottom: 24,
            child: Text(
              AppLocalizations.of(context).noticePreviewFailed,
              style: const TextStyle(color: Colors.white70),
            ),
          ),
      ],
    );
  }
}
