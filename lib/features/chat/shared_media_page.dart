import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'chat_media.dart';

/// Photos, videos, files, audio and links of one chat in tabs, like
/// Telegram's "Shared media". Each tab loads when it is first opened.
class SharedMediaPage extends StatefulWidget {
  const SharedMediaPage({required this.gateway, required this.chat, super.key});

  final ChatGateway gateway;
  final ChatSummary chat;

  @override
  State<SharedMediaPage> createState() => _SharedMediaPageState();
}

const _tabs = [
  MessageFilter.photos,
  MessageFilter.videos,
  MessageFilter.files,
  MessageFilter.audio,
  MessageFilter.links,
];

class _SharedMediaPageState extends State<SharedMediaPage> {
  String _label(AppLocalizations l, MessageFilter f) => switch (f) {
    MessageFilter.photos => l.chatFilterPhotos,
    MessageFilter.videos => l.chatFilterVideos,
    MessageFilter.files => l.chatFilterFiles,
    MessageFilter.audio => l.chatFilterAudio,
    MessageFilter.links => l.chatFilterLinks,
    MessageFilter.all => l.chatFilterAll,
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return DefaultTabController(
      length: _tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l.sharedMediaTitle),
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              for (final f in _tabs)
                Tab(key: Key('shared-tab-${f.name}'), text: _label(l, f)),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            for (final f in _tabs)
              _SharedTab(
                key: Key('shared-${f.name}'),
                gateway: widget.gateway,
                chat: widget.chat,
                filter: f,
              ),
          ],
        ),
      ),
    );
  }
}

class _SharedTab extends StatefulWidget {
  const _SharedTab({
    required this.gateway,
    required this.chat,
    required this.filter,
    super.key,
  });

  final ChatGateway gateway;
  final ChatSummary chat;
  final MessageFilter filter;

  @override
  State<_SharedTab> createState() => _SharedTabState();
}

class _SharedTabState extends State<_SharedTab>
    with AutomaticKeepAliveClientMixin {
  List<ChatMessage>? _items;
  bool _failed = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final r = await widget.gateway.search(
        widget.chat.id,
        '',
        limit: 120,
        filter: widget.filter,
      );
      if (mounted) setState(() => _items = r);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l = AppLocalizations.of(context);
    final items = _items;
    if (_failed) return Center(child: Text(l.chatLoadFailed));
    if (items == null) return const Center(child: CircularProgressIndicator());
    if (items.isEmpty) return Center(child: Text(l.sharedMediaEmpty));
    final visual =
        widget.filter == MessageFilter.photos ||
        widget.filter == MessageFilter.videos;
    if (visual) {
      return GridView.builder(
        padding: const EdgeInsets.all(2),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 140,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
        ),
        itemCount: items.length,
        itemBuilder: (context, i) {
          final m = items[i];
          final a = m.attachment;
          return InkWell(
            key: Key('shared-item-${m.id}'),
            onTap: () => unawaited(openAttachment(context, widget.gateway, m)),
            child: a == null
                ? const ColoredBox(color: Colors.black12)
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      ChatImage(gateway: widget.gateway, attachment: a),
                      if (m.kind == MessageKind.video)
                        const Center(
                          child: Icon(
                            Icons.play_circle_fill,
                            color: Colors.white70,
                            size: 36,
                          ),
                        ),
                    ],
                  ),
          );
        },
      );
    }
    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final m = items[i];
        final a = m.attachment;
        final isLink = widget.filter == MessageFilter.links;
        return ListTile(
          key: Key('shared-item-${m.id}'),
          leading: Icon(
            isLink
                ? Icons.link
                : widget.filter == MessageFilter.audio
                ? Icons.audiotrack_outlined
                : Icons.insert_drive_file_outlined,
          ),
          title: Text(
            isLink ? m.text : (a?.name ?? m.text),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            MaterialLocalizations.of(context).formatShortDate(m.date),
          ),
          onTap: a == null
              ? null
              : () => unawaited(openAttachment(context, widget.gateway, m)),
        );
      },
    );
  }
}
