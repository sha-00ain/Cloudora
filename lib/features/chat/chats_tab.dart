import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../settings/settings_controller.dart';
import '../../l10n/app_localizations.dart';
import 'archived_chats_page.dart';
import 'download_manager.dart';
import 'new_chat_pages.dart';
import 'profile_actions.dart';
import 'downloads_page.dart';
import 'folder_bar.dart';
import 'stories_bar.dart';
import 'manage_folders_page.dart';
import 'chat_labels.dart';
import '../privacy/safety_pages.dart';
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
    final settings = AppScope.maybeOf(context)?.settings;
    if (settings != null) {
      controller
        ..unreadFirst = settings.unreadFirst
        ..localPins = settings.localPins
        ..onLocalPinsChanged = settings.setLocalPins
        ..localFolders = LocalChatFolder.decode(
          settings.text('chat.localFolders'),
        )
        ..onLocalFoldersChanged = (json) =>
            settings.setPref('chat.localFolders', json);
      controller.allowedOnly = ParentalControl(settings).restriction;
      _settings = settings;
      settings.addListener(_syncSettings);
    }
    unawaited(controller.start());
  }

  SettingsController? _settings;

  void _syncSettings() {
    final s = _settings;
    if (s != null) {
      _controller?.setUnreadFirst(s.unreadFirst);
      _controller?.setAllowedOnly(ParentalControl(s).restriction);
    }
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
    _settings?.removeListener(_syncSettings);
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

  Future<void> _startNew(BuildContext context, String kind) async {
    if (kind == 'readall') {
      final messenger = ScaffoldMessenger.of(context);
      final text = AppLocalizations.of(context).chatsAllRead;
      await controller.markAllRead();
      messenger.showSnackBar(SnackBar(content: Text(text)));
      return;
    }
    final ChatSummary? chat = switch (kind) {
      'group' => await newGroupFlow(context, gateway),
      'channel' => await newChannelFlow(context, gateway),
      _ => await joinLinkFlow(context, gateway),
    };
    if (chat != null) onOpen(chat);
  }

  int _swipeChoice(BuildContext context) =>
      AppScope.maybeOf(context)?.settings.number('chat.swipe') ?? 0;

  IconData _swipeIcon(BuildContext context) => const [
    Icons.archive_outlined,
    Icons.push_pin_outlined,
    Icons.volume_off_outlined,
    Icons.mark_chat_read_outlined,
    Icons.delete_outline,
    Icons.folder_open_outlined,
  ][_swipeChoice(context).clamp(0, 5)];

  /// Swipe-left on a chat: the action chosen in Chat Settings.
  Future<void> _swipeAction(BuildContext context, ChatSummary chat) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    var ok = true;
    switch (_swipeChoice(context)) {
      case 0:
        ok = await controller.archive(chat);
        if (ok) messenger.showSnackBar(SnackBar(content: Text(l.chatArchived)));
      case 1:
        ok = await controller.setPinned(chat, !controller.isPinned(chat));
      case 2:
        ok = await controller.setMuted(
          chat,
          chat.muted ? null : const Duration(days: 3650),
        );
      case 3:
        ok = await controller.markUnread(
          chat,
          !(chat.markedUnread || chat.unread > 0),
        );
      case 4:
        if (context.mounted) await deleteChatFlow(context, gateway, chat);
      default:
        if (context.mounted) await _showActions(context, chat);
    }
    if (!ok) {
      messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
    }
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
                  controller.isPinned(chat)
                      ? Icons.push_pin
                      : Icons.push_pin_outlined,
                ),
                title: Text(
                  controller.isPinned(chat) ? l.chatUnpin : l.chatPin,
                ),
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
              if (controller.allFolders.isNotEmpty)
                ListTile(
                  key: const Key('chat-action-folder'),
                  leading: const Icon(Icons.folder_open_outlined),
                  title: Text(l.folderMoveChat),
                  onTap: () => Navigator.pop(context, 'folder'),
                ),
              ListTile(
                key: const Key('chat-action-delete'),
                leading: Icon(
                  Icons.delete_outline,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  l.chatDeleteAction,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                onTap: () => Navigator.pop(context, 'delete'),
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
              for (final f in controller.allFolders)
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
            if (pick.$1 < 0) {
              controller.setChatInLocalFolder(
                pick.$1,
                chat.id,
                included: pick.$2,
              );
            } else {
              await gateway.setChatInFolder(
                pick.$1,
                chat.id,
                included: pick.$2,
              );
            }
          } on Object {
            messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
          }
        }
        return;
      case 'delete':
        if (!context.mounted) return;
        await deleteChatFlow(context, gateway, chat);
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
        ok = await controller.setPinned(chat, !controller.isPinned(chat));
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
    if (!ok) {
      messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
    }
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
            itemBuilder: (context, i) {
              final tile = _ChatTile(
                chat: chats[i],
                gateway: gateway,
                selected: chats[i].id == controller.selectedId,
                onTap: () => onOpen(chats[i]),
                onActions: () => _showActions(context, chats[i]),
              );
              return Dismissible(
                key: ValueKey('swipe-${chats[i].id}'),
                direction: DismissDirection.endToStart,
                background: ColoredBox(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 24),
                      child: Icon(
                        _swipeIcon(context),
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
                confirmDismiss: (_) async {
                  await _swipeAction(context, chats[i]);
                  return false;
                },
                child: tile,
              );
            },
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
                  PopupMenuButton<String>(
                    key: const Key('chats-new'),
                    tooltip: l.chatNew,
                    icon: const Icon(Icons.edit_outlined),
                    onSelected: (v) => unawaited(_startNew(context, v)),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        key: const Key('new-group'),
                        value: 'group',
                        child: Row(
                          children: [
                            const Icon(Icons.group_add_outlined),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Text(
                                l.newGroup,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        key: const Key('new-channel'),
                        value: 'channel',
                        child: Row(
                          children: [
                            const Icon(Icons.campaign_outlined),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Text(
                                l.newChannel,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        key: const Key('chats-mark-all-read'),
                        value: 'readall',
                        child: Row(
                          children: [
                            const Icon(Icons.done_all),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Text(
                                l.chatMarkAllRead,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        key: const Key('new-join'),
                        value: 'join',
                        child: Row(
                          children: [
                            const Icon(Icons.link),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Text(
                                l.joinByLink,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  _DownloadsButton(gateway: gateway),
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
                            controller: controller,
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
            if (controller.allFolders.isNotEmpty)
              FolderBar(
                allLabel: l.chatFolderAll,
                folders: controller.allFolders,
                selectedId: controller.selectedFolderId,
                onSelect: controller.selectFolder,
              ),
            if (controller.selectedFolderId == null && controller.query.isEmpty)
              StoriesBar(gateway: gateway),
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
              maxLines:
                  AppScope.maybeOf(
                        context,
                      )?.settings.number('chat.listLines', fallback: 2) ==
                      3
                  ? 2
                  : 1,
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

/// Opens the download manager; a badge shows how many files are on their way.
class _DownloadsButton extends StatelessWidget {
  const _DownloadsButton({required this.gateway});
  final ChatGateway gateway;

  @override
  Widget build(BuildContext context) {
    final manager = DownloadManager.of(gateway);
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) => IconButton(
        key: const Key('chats-downloads'),
        tooltip: l.downloadsTitle,
        icon: Badge(
          isLabelVisible: manager.activeCount > 0,
          label: Text('${manager.activeCount}'),
          child: const Icon(Icons.download_outlined),
        ),
        onPressed: () => unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => DownloadsPage(manager: manager),
            ),
          ),
        ),
      ),
    );
  }
}
