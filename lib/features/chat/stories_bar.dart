import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'chat_media.dart';
import 'post_story_page.dart';

/// Row of people and channels with stories, above the chat list. Hidden when
/// nobody has a story or Telegram could not be asked.
class StoriesBar extends StatefulWidget {
  const StoriesBar({required this.gateway, super.key});

  final ChatGateway gateway;

  @override
  State<StoriesBar> createState() => _StoriesBarState();
}

class _StoriesBarState extends State<StoriesBar> {
  List<StoryChat> _chats = const [];
  bool _canPost = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final list = await widget.gateway.activeStories();
      final can = await widget.gateway.canPostStory();
      if (mounted) {
        setState(() {
          _chats = list;
          _canPost = can;
        });
      }
    } on Object {
      // Stories are optional; the chat list works without them.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_chats.isEmpty && !_canPost) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      key: const Key('stories-bar'),
      height: 86,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        children: [
          if (_canPost)
            InkWell(
              key: const Key('story-add'),
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => PostStoryPage(gateway: widget.gateway),
                  ),
                );
                unawaited(_load());
              },
              child: SizedBox(
                width: 68,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: scheme.primaryContainer,
                      child: Icon(Icons.add, color: scheme.onPrimaryContainer),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      AppLocalizations.of(context).storyAdd,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
            ),
          for (final c in _chats)
            InkWell(
              key: Key('story-${c.chatId}'),
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                await openStories(context, widget.gateway, c);
                unawaited(_load());
              },
              child: SizedBox(
                width: 68,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: c.hasUnseen
                              ? scheme.primary
                              : scheme.outlineVariant,
                          width: 2,
                        ),
                      ),
                      child: ChatAvatar(
                        gateway: widget.gateway,
                        title: c.title,
                        fileId: c.avatarFileId,
                        radius: 22,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      c.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Opens the stories of [chat] in the media viewer. Unless ghost mode is on,
/// the poster is told they were seen.
Future<void> openStories(
  BuildContext context,
  ChatGateway gateway,
  StoryChat chat,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final ghost = AppScope.maybeOf(context)?.settings.ghostNoRead == true;
  List<StoryItem> items;
  try {
    items = await gateway.stories(chat.chatId);
  } on Object {
    items = const [];
  }
  if (items.isEmpty) {
    messenger.showSnackBar(SnackBar(content: Text(l.storiesNone)));
    return;
  }
  final messages = [
    for (final s in items)
      ChatMessage(
        id: s.id,
        chatId: s.chatId,
        senderName: chat.title,
        outgoing: false,
        date: s.date,
        kind: s.isVideo ? MessageKind.video : MessageKind.photo,
        text: s.caption,
        attachment: ChatAttachment(
          fileId: s.fileId,
          name: 'story-${s.id}${s.isVideo ? '.mp4' : '.jpg'}',
          size: 0,
          mime: s.isVideo ? 'video/mp4' : 'image/jpeg',
          previewFileId: s.isVideo ? null : s.fileId,
        ),
      ),
  ];
  if (!ghost) {
    for (final s in items) {
      unawaited(
        gateway.markStorySeen(s.chatId, s.id).catchError((Object _) {}),
      );
    }
  }
  if (!context.mounted) return;
  await openAttachment(context, gateway, messages.first, siblings: messages);
}
