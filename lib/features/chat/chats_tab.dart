import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'chat_labels.dart';
import 'chat_list_controller.dart';
import 'chat_media.dart';
import 'conversation_view.dart';

/// The Chats tab (full edition). Wide windows show list and conversation side
/// by side; narrow screens open the conversation as a page.
class ChatsTab extends StatefulWidget {
  const ChatsTab({this.onUnread, super.key});

  /// Called with the unread count of chats that are not muted.
  final ValueChanged<int>? onUnread;

  @override
  State<ChatsTab> createState() => _ChatsTabState();
}

class _ChatsTabState extends State<ChatsTab> {
  static const double _wide = 900;

  ChatGateway? _gateway;
  ChatListController? _controller;
  var _started = false;
  var _lastUnread = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final factory = AppScope.of(context).chatFactory;
    if (factory == null) return;
    final gateway = factory();
    final controller = ChatListController(gateway)..addListener(_reportUnread);
    _gateway = gateway;
    _controller = controller;
    unawaited(controller.start());
  }

  void _reportUnread() {
    final c = _controller;
    if (c == null) return;
    final n = c.totalUnread;
    if (n == _lastUnread) return;
    _lastUnread = n;
    // The listener can fire during a build of the parent; defer.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onUnread?.call(n);
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    unawaited(_gateway?.dispose());
    super.dispose();
  }

  void _open(ChatSummary chat) {
    final c = _controller!;
    if (MediaQuery.sizeOf(context).width >= _wide) {
      c.select(chat.id);
      return;
    }
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: SafeArea(
              child: ConversationView(
                key: ValueKey(chat.id),
                gateway: _gateway!,
                chat: chat,
                picker: AppScope.of(context).filePicker,
                onBack: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final list = ChatListView(
          controller: controller,
          gateway: _gateway!,
          onOpen: _open,
        );
        if (box.maxWidth < _wide) return list;
        return Row(
          children: [
            SizedBox(width: 340, child: list),
            const VerticalDivider(width: 1),
            Expanded(
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) {
                  final chat = controller.selected;
                  if (chat == null) {
                    return Center(
                      child: Text(AppLocalizations.of(context).chatPick),
                    );
                  }
                  return ConversationView(
                    key: ValueKey(chat.id),
                    gateway: _gateway!,
                    chat: chat,
                    picker: AppScope.of(context).filePicker,
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class ChatListView extends StatelessWidget {
  const ChatListView({
    required this.controller,
    required this.gateway,
    required this.onOpen,
    super.key,
  });

  final ChatListController controller;
  final ChatGateway gateway;
  final ValueChanged<ChatSummary> onOpen;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final chats = controller.chats;
        Widget body;
        if (controller.status == ChatListStatus.loading && chats.isEmpty) {
          body = const Center(child: CircularProgressIndicator());
        } else if (controller.status == ChatListStatus.error && chats.isEmpty) {
          body = Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(l.chatLoadFailed),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: controller.load,
                  child: Text(l.tryAgain),
                ),
              ],
            ),
          );
        } else if (chats.isEmpty) {
          body = Center(child: Text(l.chatEmpty));
        } else {
          body = ListView.builder(
            itemCount: chats.length,
            itemBuilder: (context, i) => _ChatTile(
              chat: chats[i],
              gateway: gateway,
              selected: chats[i].id == controller.selectedId,
              onTap: () => onOpen(chats[i]),
            ),
          );
        }
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: TextField(
                onChanged: controller.setQuery,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: l.chatSearch,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            Expanded(child: body),
          ],
        );
      },
    );
  }
}

class _ChatTile extends StatelessWidget {
  const _ChatTile({
    required this.chat,
    required this.gateway,
    required this.selected,
    required this.onTap,
  });

  final ChatSummary chat;
  final ChatGateway gateway;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final date = chat.lastDate;
    return ListTile(
      selected: selected,
      onTap: onTap,
      leading: ChatAvatar(
        key: ValueKey('${chat.id}-${chat.avatarFileId}'),
        gateway: gateway,
        title: chatTitle(l, chat),
        fileId: chat.avatarFileId,
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              chatTitle(l, chat),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (chat.muted) const Icon(Icons.volume_off, size: 14),
        ],
      ),
      subtitle: Text(
        lastMessageLabel(l, chat),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (date != null)
            Text(
              formatChatTime(l, date),
              style: Theme.of(context).textTheme.labelSmall,
            ),
          if (chat.unread > 0)
            Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: chat.muted ? scheme.outline : scheme.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${chat.unread}',
                style: TextStyle(color: scheme.onPrimary, fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }
}
