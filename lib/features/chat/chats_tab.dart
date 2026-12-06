import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'archived_chats_page.dart';
import 'manage_folders_page.dart';
import 'chat_labels.dart';
import 'chat_list_controller.dart';
import 'chat_media.dart';
import 'conversation_view.dart';

/// The Chats tab (full edition). Wide windows show list and conversation side
/// by side; narrow screens open the conversation as a page.
class ChatsTab extends StatefulWidget {
  const ChatsTab({required this.gateway, this.onUnread, super.key});

  /// Owned by the home shell, shared with the Contacts tab.
  final ChatGateway gateway;

  /// Called with the unread count of chats that are not muted.
  final ValueChanged<int>? onUnread;

  @override
  State<ChatsTab> createState() => _ChatsTabState();
}

class _ChatsTabState extends State<ChatsTab> {
  static const double _wide = 900;

  ChatGateway get _gateway => widget.gateway;
  ChatListController? _controller;
  var _started = false;
  var _lastUnread = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final controller = ChatListController(
      widget.gateway,
      passcode: AppScope.maybeOf(context)?.passcode,
    )..addListener(_reportUnread);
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
                gateway: _gateway,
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
          gateway: _gateway,
          onOpen: _open,
        );
        if (box.maxWidth < _wide) {
          return list;
        }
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
                    gateway: _gateway,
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

  bool _canReveal(BuildContext context) {
    final lock = AppScope.maybeOf(context)?.passcode;
    return lock != null &&
        lock.isSet &&
        !lock.inDecoyMode &&
        lock.hiddenChatIds.isNotEmpty;
  }

  Future<void> _toggleReveal(BuildContext context) async {
    final lock = AppScope.maybeOf(context)!.passcode!;
    if (lock.hiddenRevealed) {
      lock.concealHidden();
      return;
    }
    final l = AppLocalizations.of(context);
    final pin = TextEditingController();
    var wrong = false;
    await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(l.chatShowHidden),
          content: TextField(
            key: const Key('reveal-pin'),
            controller: pin,
            obscureText: true,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: l.passcodeCurrent,
              errorText: wrong ? l.passcodeWrong : null,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l.cancel),
            ),
            FilledButton(
              key: const Key('reveal-confirm'),
              onPressed: () async {
                if (await lock.revealHidden(pin.text)) {
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } else {
                  setState(() => wrong = true);
                }
              },
              child: Text(l.vaultContinue),
            ),
          ],
        ),
      ),
    );
  }

  /// Long-press (or secondary-click) menu: mute / unmute and pin / unpin.
  Future<void> _showActions(BuildContext context, ChatSummary chat) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final lock = AppScope.maybeOf(context)?.passcode;
    final hideAllowed = lock != null && lock.isSet && !lock.inDecoyMode;
    final hidden = lock?.hiddenChatIds.contains(chat.id) ?? false;
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                key: const Key('chat-action-pin'),
                leading: Icon(
                  chat.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                ),
                title: Text(chat.pinned ? l.chatUnpin : l.chatPin),
                onTap: () => Navigator.pop(context, 'pin'),
              ),
              if (hideAllowed)
                ListTile(
                  key: Key(hidden ? 'chat-action-unhide' : 'chat-action-hide'),
                  leading: Icon(
                    hidden
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  title: Text(hidden ? l.chatUnhide : l.chatHide),
                  onTap: () =>
                      Navigator.pop(context, hidden ? 'unhide' : 'hide'),
                ),
              ListTile(
                key: Key(
                  chat.markedUnread || chat.unread > 0
                      ? 'chat-action-read'
                      : 'chat-action-unread',
                ),
                leading: Icon(
                  chat.markedUnread || chat.unread > 0
                      ? Icons.mark_chat_read_outlined
                      : Icons.mark_chat_unread_outlined,
                ),
                title: Text(
                  chat.markedUnread || chat.unread > 0
                      ? l.chatMarkRead
                      : l.chatMarkUnread,
                ),
                onTap: () => Navigator.pop(
                  context,
                  chat.markedUnread || chat.unread > 0 ? 'read' : 'unread',
                ),
              ),
              if (controller.folders.isNotEmpty)
                ListTile(
                  key: const Key('chat-action-folder'),
                  leading: const Icon(Icons.folder_open_outlined),
                  title: Text(l.folderMoveChat),
                  onTap: () => Navigator.pop(context, 'folder'),
                ),
              ListTile(
                key: const Key('chat-action-archive'),
                leading: const Icon(Icons.archive_outlined),
                title: Text(l.chatArchive),
                onTap: () => Navigator.pop(context, 'archive'),
              ),
              if (chat.muted)
                ListTile(
                  key: const Key('chat-action-unmute'),
                  leading: const Icon(Icons.volume_up_outlined),
                  title: Text(l.chatUnmute),
                  onTap: () => Navigator.pop(context, 'unmute'),
                )
              else ...[
                ListTile(
                  key: const Key('chat-action-mute-1h'),
                  leading: const Icon(Icons.volume_off_outlined),
                  title: Text('${l.chatMute} · ${l.chatMute1h}'),
                  onTap: () => Navigator.pop(context, 'mute-1h'),
                ),
                ListTile(
                  key: const Key('chat-action-mute-8h'),
                  leading: const Icon(Icons.volume_off_outlined),
                  title: Text('${l.chatMute} · ${l.chatMute8h}'),
                  onTap: () => Navigator.pop(context, 'mute-8h'),
                ),
                ListTile(
                  key: const Key('chat-action-mute-2d'),
                  leading: const Icon(Icons.volume_off_outlined),
                  title: Text('${l.chatMute} · ${l.chatMute2d}'),
                  onTap: () => Navigator.pop(context, 'mute-2d'),
                ),
                ListTile(
                  key: const Key('chat-action-mute-forever'),
                  leading: const Icon(Icons.volume_off_outlined),
                  title: Text('${l.chatMute} · ${l.chatMuteForever}'),
                  onTap: () => Navigator.pop(context, 'mute-forever'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (action == null) return;
    bool ok;
    switch (action) {
      case 'folder':
        final pick = await showDialog<(int, bool)>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(l.folderMoveChat),
            children: [
              for (final f in controller.folders)
                ListTile(
                  key: Key('folder-row-${f.id}'),
                  title: Text(f.title),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: Key('folder-add-${f.id}'),
                        tooltip: l.folderAddHere,
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: () => Navigator.pop(context, (f.id, true)),
                      ),
                      IconButton(
                        key: Key('folder-remove-${f.id}'),
                        tooltip: l.folderRemoveHere,
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () => Navigator.pop(context, (f.id, false)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
        if (pick != null) {
          try {
            await gateway.setChatInFolder(pick.$1, chat.id, included: pick.$2);
          } on Object {
            messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
          }
        }
        return;
      case 'archive':
        if (await controller.archive(chat)) {
          messenger.showSnackBar(SnackBar(content: Text(l.chatArchived)));
        } else {
          messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
        }
        return;
      case 'unread':
      case 'read':
        if (!await controller.markUnread(chat, action == 'unread')) {
          messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
        }
        return;
      case 'hide':
        try {
          await lock!.hideChat(chat.id);
          ok = true;
        } on Object {
          ok = false;
        }
        if (ok) messenger.showSnackBar(SnackBar(content: Text(l.chatHidden)));
        return;
      case 'unhide':
        await lock!.unhideChat(chat.id);
        return;
      case 'pin':
        ok = await controller.setPinned(chat, !chat.pinned);
      case 'unmute':
        ok = await controller.setMuted(chat, null);
      case 'mute-1h':
        ok = await controller.setMuted(chat, const Duration(hours: 1));
      case 'mute-8h':
        ok = await controller.setMuted(chat, const Duration(hours: 8));
      case 'mute-2d':
        ok = await controller.setMuted(chat, const Duration(days: 2));
      default:
        ok = await controller.setMuted(chat, muteForever);
    }
    if (!ok)
      messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final chats = controller.chats;
        Widget body;
        final status = controller.selectedFolderId == null
            ? controller.status
            : controller.folderStatus;
        if (status == ChatListStatus.loading && chats.isEmpty) {
          body = const Center(child: CircularProgressIndicator());
        } else if (status == ChatListStatus.error && chats.isEmpty) {
          body = Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(l.chatLoadFailed),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () {
                    final folder = controller.selectedFolderId;
                    if (folder == null) {
                      controller.load();
                    } else {
                      controller
                        ..selectedFolderId = null
                        ..selectFolder(folder);
                    }
                  },
                  child: Text(l.tryAgain),
                ),
              ],
            ),
          );
        } else if (chats.isEmpty) {
          body = Center(
            child: Text(
              controller.selectedFolderId == null
                  ? l.chatEmpty
                  : l.chatFolderEmpty,
            ),
          );
        } else {
          body = ListView.builder(
            itemCount: chats.length,
            itemBuilder: (context, i) => _ChatTile(
              chat: chats[i],
              gateway: gateway,
              selected: chats[i].id == controller.selectedId,
              onTap: () => onOpen(chats[i]),
              onActions: () => _showActions(context, chats[i]),
            ),
          );
        }
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Row(
                children: [
                  Expanded(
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
                  IconButton(
                    key: const Key('chats-archived'),
                    tooltip: AppLocalizations.of(context).chatArchivedTitle,
                    icon: const Icon(Icons.archive_outlined),
                    onPressed: () => unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ArchivedChatsPage(
                            controller: controller,
                            gateway: gateway,
                            onOpen: onOpen,
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('chats-folders'),
                    tooltip: AppLocalizations.of(context).foldersManage,
                    icon: const Icon(Icons.folder_outlined),
                    onPressed: () => unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ManageFoldersPage(
                            gateway: gateway,
                            chats: controller.chats,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_canReveal(context))
                    IconButton(
                      key: const Key('chats-reveal'),
                      tooltip:
                          AppScope.maybeOf(context)!.passcode!.hiddenRevealed
                          ? l.chatHideAgain
                          : l.chatShowHidden,
                      icon: Icon(
                        AppScope.maybeOf(context)!.passcode!.hiddenRevealed
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                      onPressed: () => _toggleReveal(context),
                    ),
                ],
              ),
            ),
            if (controller.folders.isNotEmpty)
              SizedBox(
                height: 44,
                child: ListView(
                  key: const Key('chat-folders'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    _FolderChip(
                      key: const Key('folder-all'),
                      label: l.chatFolderAll,
                      selected: controller.selectedFolderId == null,
                      onTap: () => controller.selectFolder(null),
                    ),
                    for (final f in controller.folders)
                      _FolderChip(
                        key: Key('folder-${f.id}'),
                        label: f.title,
                        selected: controller.selectedFolderId == f.id,
                        onTap: () => controller.selectFolder(f.id),
                      ),
                  ],
                ),
              ),
            Expanded(child: body),
          ],
        );
      },
    );
  }
}

class _FolderChip extends StatelessWidget {
  const _FolderChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 8),
    child: ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    ),
  );
}

class _ChatTile extends StatelessWidget {
  const _ChatTile({
    required this.chat,
    required this.gateway,
    required this.selected,
    required this.onTap,
    required this.onActions,
  });

  final ChatSummary chat;
  final ChatGateway gateway;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onActions;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final date = chat.lastDate;
    return ListTile(
      selected: selected,
      onTap: onTap,
      onLongPress: onActions,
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
      subtitle: chat.draft.isNotEmpty
          ? Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${l.chatDraftLabel} ',
                    style: TextStyle(color: scheme.error),
                  ),
                  TextSpan(text: chat.draft),
                ],
              ),
              key: const Key('chat-draft'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            )
          : Text(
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
          if (chat.unread == 0 && chat.markedUnread)
            Container(
              key: const Key('chat-marked-unread'),
              margin: const EdgeInsets.only(top: 6),
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: chat.muted ? scheme.outline : scheme.primary,
                shape: BoxShape.circle,
              ),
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
