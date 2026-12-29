import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'chat_labels.dart';
import 'chat_media.dart';
import '../settings/settings_controller.dart';
import 'profile_actions.dart';
import 'shared_media_page.dart';

String presenceText(
  AppLocalizations l,
  MaterialLocalizations m,
  ContactProfile p,
) {
  switch (p.presence) {
    case PresenceKind.online:
      return l.contactOnline;
    case PresenceKind.recently:
      return l.contactRecently;
    case PresenceKind.lastWeek:
      return l.contactLastWeek;
    case PresenceKind.lastMonth:
      return l.contactLastMonth;
    case PresenceKind.longAgo:
      return l.contactLongAgo;
    case PresenceKind.lastSeen:
      final t = p.lastSeen;
      if (t == null) return '';
      final when =
          '${m.formatShortDate(t)} ${m.formatTimeOfDay(TimeOfDay.fromDateTime(t))}';
      return l.contactLastSeen(when);
    case PresenceKind.hidden:
      return '';
  }
}

/// What Telegram shows when you tap a person's photo: large photo, name and
/// status, phone, username, bio, and quick actions (message, call, mute, block).
class ContactInfoPage extends StatefulWidget {
  const ContactInfoPage({
    required this.gateway,
    required this.chat,
    this.onCall,
    super.key,
  });

  final ChatGateway gateway;
  final ChatSummary chat;

  /// Starts a voice call; `null` hides the Call button.
  final VoidCallback? onCall;

  @override
  State<ContactInfoPage> createState() => _ContactInfoPageState();
}

class _ContactInfoPageState extends State<ContactInfoPage> {
  ContactProfile? _profile;
  bool _failed = false;
  late bool _muted = widget.chat.muted;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final p = await widget.gateway.contactProfile(widget.chat.id);
      if (mounted) setState(() => _profile = p);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _say(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _copy(String text) async {
    final done = AppLocalizations.of(context).contactCopied;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _say(done);
  }

  Future<void> _toggleMute() async {
    final failed = AppLocalizations.of(context).chatActionFailed;
    final choice = await askMuteDuration(context, muted: _muted);
    if (choice == null) return;
    try {
      await widget.gateway.setMuted(widget.chat.id, choice.duration);
      if (mounted) setState(() => _muted = choice.duration != null);
    } on Object {
      if (mounted) _say(failed);
    }
  }

  Future<void> _editContact(ContactProfile p) async {
    final failed = AppLocalizations.of(context).chatActionFailed;
    final parts = p.name.split(' ');
    final name = await askContactName(
      context,
      first: parts.first,
      last: parts.length > 1 ? parts.sublist(1).join(' ') : '',
    );
    if (name == null) return;
    try {
      await widget.gateway.addContact(p.userId, name.$1, name.$2);
      await _load();
    } on Object {
      if (mounted) _say(failed);
    }
  }

  Future<void> _removeContact(ContactProfile p) async {
    final l = AppLocalizations.of(context);
    final ok = await confirmAction(
      context,
      title: l.contactRemoveTitle,
      body: l.contactRemoveBody,
      action: l.contactRemove,
    );
    if (!ok) return;
    try {
      await widget.gateway.removeContact(p.userId);
      await _load();
    } on Object {
      if (mounted) _say(l.chatActionFailed);
    }
  }

  Future<void> _deleteChat() async {
    final done = await deleteChatFlow(context, widget.gateway, widget.chat);
    if (done && mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _toggleBlock(ContactProfile p) async {
    final failed = AppLocalizations.of(context).chatActionFailed;
    try {
      await widget.gateway.setBlocked(p.userId, blocked: !p.blocked);
      await _load();
    } on Object {
      if (mounted) _say(failed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final p = _profile;
    final title = chatTitle(l, widget.chat);
    return Scaffold(
      appBar: AppBar(title: Text(l.contactInfoTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ChatAvatar(
              gateway: widget.gateway,
              title: title,
              fileId: widget.chat.avatarFileId,
              radius: 56,
              key: const Key('contact-avatar'),
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              p?.name ?? title,
              key: const Key('contact-name'),
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
          ),
          if (p != null) ...[
            Center(
              child: Text(
                [
                  if (p.isBot) l.contactBot,
                  presenceText(l, MaterialLocalizations.of(context), p),
                ].where((e) => e.isNotEmpty).join(' · '),
                key: const Key('contact-status'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: p.presence == PresenceKind.online
                      ? theme.colorScheme.primary
                      : theme.colorScheme.outline,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _Action(
                  key: const Key('contact-message'),
                  icon: Icons.chat_bubble_outline,
                  label: l.contactMessage,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                if (widget.onCall != null && !p.isBot)
                  _Action(
                    key: const Key('contact-call'),
                    icon: Icons.call_outlined,
                    label: l.contactCall,
                    onTap: widget.onCall!,
                  ),
                _Action(
                  key: const Key('contact-share'),
                  icon: Icons.share_outlined,
                  label: l.contactShare,
                  onTap: () => unawaited(
                    shareContactFlow(context, widget.gateway, p.userId),
                  ),
                ),
                _Action(
                  key: const Key('contact-mute'),
                  icon: _muted
                      ? Icons.notifications_off_outlined
                      : Icons.notifications_none,
                  label: _muted ? l.contactUnmute : l.contactMute,
                  onTap: _toggleMute,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  if (p.phone != null)
                    ListTile(
                      key: const Key('contact-phone'),
                      title: Text(
                        AppScope.maybeOf(context)?.settings.streamerMode == true
                            ? maskPhone(p.phone!)
                            : p.phone!,
                      ),
                      subtitle: Text(l.contactPhone),
                      onLongPress: () => _copy(p.phone!),
                      onTap: () => _copy(p.phone!),
                    ),
                  if (p.username != null)
                    ListTile(
                      key: const Key('contact-username'),
                      title: Text('@${p.username}'),
                      subtitle: Text(l.contactUsername),
                      onTap: () => _copy('@${p.username}'),
                    ),
                  if (p.bio.isNotEmpty)
                    ListTile(
                      key: const Key('contact-bio'),
                      title: Text(p.bio),
                      subtitle: Text(l.contactBio),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                key: const Key('contact-shared-media'),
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
            ),
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(
                    key: Key(p.isContact ? 'contact-edit' : 'contact-add'),
                    leading: Icon(
                      p.isContact ? Icons.edit_outlined : Icons.person_add_alt,
                    ),
                    title: Text(p.isContact ? l.contactEdit : l.contactAdd),
                    onTap: () => unawaited(_editContact(p)),
                  ),
                  if (p.isContact)
                    ListTile(
                      key: const Key('contact-remove'),
                      leading: const Icon(Icons.person_remove_outlined),
                      title: Text(l.contactRemove),
                      onTap: () => unawaited(_removeContact(p)),
                    ),
                  ListTile(
                    key: const Key('contact-clear'),
                    leading: const Icon(Icons.cleaning_services_outlined),
                    title: Text(l.chatClearHistory),
                    onTap: () => unawaited(
                      clearHistoryFlow(context, widget.gateway, widget.chat),
                    ),
                  ),
                  ListTile(
                    key: const Key('contact-delete-chat'),
                    leading: Icon(
                      Icons.delete_outline,
                      color: theme.colorScheme.error,
                    ),
                    title: Text(
                      l.chatDeleteAction,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                    onTap: () => unawaited(_deleteChat()),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (p.blocked)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  l.contactBlockedNote,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                key: const Key('contact-block'),
                leading: Icon(
                  p.blocked ? Icons.lock_open : Icons.block,
                  color: p.blocked ? null : theme.colorScheme.error,
                ),
                title: Text(
                  p.blocked ? l.contactUnblock : l.contactBlock,
                  style: TextStyle(
                    color: p.blocked ? null : theme.colorScheme.error,
                  ),
                ),
                onTap: () => _toggleBlock(p),
              ),
            ),
          ] else if (_failed)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Text(
                l.contactLoadFailed,
                key: const Key('contact-failed'),
                textAlign: TextAlign.center,
              ),
            )
          else
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: FilledButton.tonal(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        minimumSize: const Size(84, 64),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    ),
  );
}
