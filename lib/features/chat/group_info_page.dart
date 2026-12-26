import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'admin_rights_dialog.dart';
import 'group_info_controller.dart';
import 'chat_statistics_page.dart';
import 'join_requests_page.dart';
import 'chat_media.dart';
import 'member_permissions_dialog.dart';
import 'new_chat_pages.dart';
import 'profile_actions.dart';
import 'shared_media_page.dart';

String slowModeLabel(AppLocalizations l, int seconds) => switch (seconds) {
  0 => l.slowModeOff,
  < 60 => l.slowModeSeconds(seconds),
  < 3600 => l.slowModeMinutes(seconds ~/ 60),
  _ => l.slowModeHours(seconds ~/ 3600),
};

/// Members, description and admin tools of a group or channel. [onLeft] is
/// called after the user left, so the caller can close the chat.
class GroupInfoPage extends StatefulWidget {
  const GroupInfoPage({
    super.key,
    required this.gateway,
    required this.chat,
    this.onLeft,
  });

  final ChatGateway gateway;
  final ChatSummary chat;
  final VoidCallback? onLeft;

  @override
  State<GroupInfoPage> createState() => _GroupInfoPageState();
}

class _GroupInfoPageState extends State<GroupInfoPage> {
  late final GroupInfoController _c = GroupInfoController(
    widget.gateway,
    widget.chat,
  )..addListener(_notice);

  @override
  void initState() {
    super.initState();
    unawaited(_c.load());
  }

  void _notice() {
    final n = _c.notice;
    if (n == null || !mounted) return;
    _c.clearNotice();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).chatActionFailed)),
    );
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<String?> _ask(String title, String initial, {int maxLines = 1}) async {
    final l = AppLocalizations.of(context);
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const Key('group-edit-field'),
          controller: controller,
          autofocus: true,
          maxLines: maxLines,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('group-edit-save'),
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(l.chatSave),
          ),
        ],
      ),
    );
    return result;
  }

  Future<void> _slowMode() async {
    final l = AppLocalizations.of(context);
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l.slowModeTitle),
        children: [
          for (final s in GroupInfoController.slowModeSteps)
            SimpleDialogOption(
              key: Key('slow-$s'),
              onPressed: () => Navigator.pop(context, s),
              child: Text(slowModeLabel(l, s)),
            ),
        ],
      ),
    );
    if (picked != null) await _c.setSlowMode(picked);
  }

  late bool _muted = widget.chat.muted;

  Future<void> _mute() async {
    final failed = AppLocalizations.of(context).chatActionFailed;
    final messenger = ScaffoldMessenger.of(context);
    final choice = await askMuteDuration(context, muted: _muted);
    if (choice == null) return;
    try {
      await widget.gateway.setMuted(widget.chat.id, choice.duration);
      if (mounted) setState(() => _muted = choice.duration != null);
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  Future<void> _addBot() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final name = TextEditingController();
    var admin = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(l.groupAddBot),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('group-bot-name'),
                controller: name,
                autofocus: true,
                decoration: InputDecoration(hintText: l.groupBotUsername),
              ),
              CheckboxListTile(
                key: const Key('group-bot-admin'),
                contentPadding: EdgeInsets.zero,
                title: Text(l.groupBotAsAdmin),
                value: admin,
                onChanged: (v) => setState(() => admin = v ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.cancel),
            ),
            FilledButton(
              key: const Key('group-bot-add'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.groupAddBot),
            ),
          ],
        ),
      ),
    );
    // Not disposed here: the dialog is still animating out and would read it.
    final username = name.text;
    if (ok != true || !mounted) return;
    try {
      final bot = await widget.gateway.findBot(username);
      if (bot == null) {
        messenger.showSnackBar(SnackBar(content: Text(l.groupBotNotFound)));
        return;
      }
      await widget.gateway.addMembers(widget.chat.id, [bot.userId]);
      if (admin) {
        await widget.gateway.setAdmin(widget.chat.id, bot.userId, admin: true);
      }
      messenger.showSnackBar(
        SnackBar(content: Text(l.groupBotAdded(bot.name))),
      );
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.groupBotFailed)));
    }
  }

  Future<void> _addMembers() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ids = await Navigator.of(context).push<List<int>>(
      MaterialPageRoute(
        builder: (_) => ContactPickerPage(
          gateway: widget.gateway,
          title: l.addMembers,
          actionLabel: l.addMembers,
          excludeUserIds: {for (final m in _c.members) m.userId},
        ),
      ),
    );
    if (ids == null || ids.isEmpty) return;
    try {
      await widget.gateway.addMembers(widget.chat.id, ids);
      messenger.showSnackBar(SnackBar(content: Text(l.membersAdded)));
      await _c.load();
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
    }
  }

  Future<void> _invite() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final link = await _c.inviteLink();
    if (link == null || !mounted) return;
    await Clipboard.setData(ClipboardData(text: link));
    messenger.showSnackBar(SnackBar(content: Text(l.inviteLinkCopied)));
  }

  Future<void> _leave() async {
    final l = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.leaveChatTitle),
        content: Text(l.leaveChatBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('leave-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.leaveChat),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (await _c.leave() && mounted) {
      widget.onLeft?.call();
      Navigator.of(context).pop();
    }
  }

  Future<void> _memberMenu(ChatMember m) async {
    final l = AppLocalizations.of(context);
    final canPromote = _c.details?.rights.canPromote ?? false;
    final canRestrictMembers =
        (_c.details?.rights.canRestrict ?? false) &&
        widget.chat.kind == ChatKind.group;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canPromote && m.role == MemberRole.member)
              ListTile(
                key: const Key('member-make-admin'),
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: Text(l.memberMakeAdmin),
                onTap: () => Navigator.pop(context, 'admin'),
              ),
            if (canPromote && m.role == MemberRole.admin)
              ListTile(
                key: const Key('member-edit-admin'),
                leading: const Icon(Icons.tune),
                title: Text(l.adminEditRights),
                onTap: () => Navigator.pop(context, 'rights'),
              ),
            if (canPromote && m.role == MemberRole.admin)
              ListTile(
                key: const Key('member-remove-admin'),
                leading: const Icon(Icons.remove_moderator_outlined),
                title: Text(l.memberRemoveAdmin),
                onTap: () => Navigator.pop(context, 'demote'),
              ),
            if (canRestrictMembers &&
                (m.role == MemberRole.member ||
                    m.role == MemberRole.restricted))
              ListTile(
                key: const Key('member-remove'),
                leading: const Icon(Icons.person_remove_outlined),
                title: Text(l.memberRemove),
                onTap: () => Navigator.pop(context, 'remove'),
              ),
            if (canRestrictMembers &&
                (m.role == MemberRole.member ||
                    m.role == MemberRole.restricted))
              ListTile(
                key: const Key('member-ban'),
                leading: const Icon(Icons.block),
                title: Text(l.memberBan),
                onTap: () => Navigator.pop(context, 'ban'),
              ),
          ],
        ),
      ),
    );
    if (action == 'admin') await _c.setAdmin(m, admin: true);
    if (action == 'demote') await _c.setAdmin(m, admin: false);
    if (action == 'rights') {
      final current = await _c.adminRightsOf(m);
      if (!mounted) return;
      final edited = await editAdminRights(
        context,
        current ?? const AdminRights(),
      );
      if (edited != null) await _c.saveAdminRights(m, edited);
    }
    if (action == 'remove') await _c.remove(m);
    if (action == 'ban') await _c.remove(m, ban: true);
  }

  bool _hasMenu(ChatMember m, MyChatRights r, bool canRestrictMembers) =>
      (canRestrictMembers &&
          (m.role == MemberRole.member || m.role == MemberRole.restricted)) ||
      (r.canPromote &&
          (m.role == MemberRole.member || m.role == MemberRole.admin));

  String _role(AppLocalizations l, MemberRole r) => switch (r) {
    MemberRole.owner => l.roleOwner,
    MemberRole.admin => l.roleAdmin,
    MemberRole.restricted => l.roleRestricted,
    MemberRole.member => '',
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.chat.title)),
      body: ListenableBuilder(
        listenable: _c,
        builder: (context, _) {
          if (_c.status == GroupInfoStatus.loading) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = _c.details;
          if (_c.status == GroupInfoStatus.error || d == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l.groupLoadFailed),
                  TextButton(
                    onPressed: () => unawaited(_c.load()),
                    child: Text(l.tryAgain),
                  ),
                ],
              ),
            );
          }
          final canRestrictMembers =
              d.rights.canRestrict && widget.chat.kind == ChatKind.group;
          return ListView(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 4),
                child: Center(
                  child: ChatAvatar(
                    gateway: widget.gateway,
                    title: d.title,
                    fileId: widget.chat.avatarFileId,
                    radius: 48,
                  ),
                ),
              ),
              ListTile(
                key: const Key('group-title'),
                title: Text(d.title),
                subtitle: Text(l.groupMemberCount(d.memberCount)),
                trailing: d.rights.canEditInfo
                    ? IconButton(
                        key: const Key('group-rename'),
                        tooltip: l.groupRename,
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () async {
                          final t = await _ask(l.groupRename, d.title);
                          if (t != null) await _c.rename(t);
                        },
                      )
                    : null,
              ),
              ListTile(
                key: const Key('group-description'),
                title: Text(
                  d.description.isEmpty ? l.groupNoDescription : d.description,
                ),
                trailing: d.rights.canEditInfo
                    ? IconButton(
                        key: const Key('group-describe'),
                        tooltip: l.groupDescription,
                        icon: const Icon(Icons.edit_note),
                        onPressed: () async {
                          final t = await _ask(
                            l.groupDescription,
                            d.description,
                            maxLines: 4,
                          );
                          if (t != null) await _c.setDescription(t);
                        },
                      )
                    : null,
              ),
              ListTile(
                key: const Key('group-shared-media'),
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(l.sharedMediaOpen),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(
                  Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => SharedMediaPage(
                        gateway: widget.gateway,
                        chat: widget.chat,
                      ),
                    ),
                  ),
                ),
              ),
              if (d.canToggleProtected)
                SwitchListTile(
                  key: const Key('group-protected'),
                  secondary: const Icon(Icons.shield_outlined),
                  title: Text(l.groupProtectedTitle),
                  subtitle: Text(l.groupProtectedNote),
                  value: d.protectedContent,
                  onChanged: _c.setProtectedContent,
                ),
              if (d.rights.isAdmin)
                ListTile(
                  key: const Key('group-statistics'),
                  leading: const Icon(Icons.bar_chart),
                  title: Text(l.statTitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => unawaited(
                    Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => ChatStatisticsPage(
                          gateway: widget.gateway,
                          chat: widget.chat,
                        ),
                      ),
                    ),
                  ),
                ),
              if (d.rights.canInvite)
                ListTile(
                  key: const Key('group-join-requests'),
                  leading: const Icon(Icons.how_to_reg_outlined),
                  title: Text(l.joinRequestsTitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => unawaited(
                    Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => JoinRequestsPage(
                          gateway: widget.gateway,
                          chat: widget.chat,
                        ),
                      ),
                    ),
                  ),
                ),
              if (canRestrictMembers)
                ListTile(
                  key: const Key('group-slow'),
                  leading: const Icon(Icons.hourglass_bottom),
                  title: Text(l.slowModeTitle),
                  subtitle: Text(slowModeLabel(l, d.slowModeSeconds)),
                  onTap: _slowMode,
                ),
              if (canRestrictMembers)
                ListTile(
                  key: const Key('group-permissions'),
                  leading: const Icon(Icons.admin_panel_settings_outlined),
                  title: Text(l.permissionsTitle),
                  onTap: () async {
                    final current = await _c.permissions();
                    if (current == null || !context.mounted) return;
                    final next = await editMemberPermissions(context, current);
                    if (next != null && next != current) {
                      await _c.savePermissions(next);
                    }
                  },
                ),
              ListTile(
                key: const Key('group-mute'),
                leading: Icon(
                  _muted
                      ? Icons.notifications_off_outlined
                      : Icons.notifications_none,
                ),
                title: Text(_muted ? l.chatUnmute : l.chatMute),
                onTap: () => unawaited(_mute()),
              ),
              ListTile(
                key: const Key('group-clear'),
                leading: const Icon(Icons.cleaning_services_outlined),
                title: Text(l.chatClearHistory),
                onTap: () => unawaited(
                  clearHistoryFlow(context, widget.gateway, widget.chat),
                ),
              ),
              if (d.rights.canInvite)
                ListTile(
                  key: const Key('group-add-bot'),
                  leading: const Icon(Icons.smart_toy_outlined),
                  title: Text(l.groupAddBot),
                  onTap: () => unawaited(_addBot()),
                ),
              if (d.rights.canInvite)
                ListTile(
                  key: const Key('group-add-members'),
                  leading: const Icon(Icons.person_add_alt),
                  title: Text(l.addMembers),
                  onTap: () => unawaited(_addMembers()),
                ),
              if (d.rights.canInvite)
                ListTile(
                  key: const Key('group-invite'),
                  leading: const Icon(Icons.link),
                  title: Text(l.inviteLinkCreate),
                  onTap: _invite,
                ),
              const Divider(),
              if (widget.chat.kind == ChatKind.group || d.rights.isAdmin) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: TextField(
                    key: const Key('member-search'),
                    onChanged: (v) => unawaited(_c.search(v)),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: l.membersSearch,
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                for (final m in _c.members)
                  ListTile(
                    key: Key('member-${m.userId}'),
                    leading: CircleAvatar(
                      child: Text(
                        m.name.isEmpty ? '?' : m.name.characters.first,
                      ),
                    ),
                    title: Text(m.name),
                    subtitle: _role(l, m.role).isEmpty
                        ? null
                        : Text(_role(l, m.role)),
                    onLongPress: _hasMenu(m, d.rights, canRestrictMembers)
                        ? () => unawaited(_memberMenu(m))
                        : null,
                  ),
              ] else
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(l.channelMembersHidden),
                ),
              const Divider(),
              ListTile(
                key: const Key('group-leave'),
                leading: Icon(
                  Icons.exit_to_app,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  l.leaveChat,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                onTap: _leave,
              ),
            ],
          );
        },
      ),
    );
  }
}
