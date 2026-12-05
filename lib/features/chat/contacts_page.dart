import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'chat_media.dart';
import 'conversation_view.dart';

/// The user's Telegram contacts; tapping one opens the private chat.
class ContactsPage extends StatefulWidget {
  const ContactsPage({required this.gateway, super.key});

  final ChatGateway gateway;

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  List<ContactSummary> _all = const [];
  var _loading = true;
  var _failed = false;
  var _query = '';
  var _opening = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final list = await widget.gateway.contacts();
      if (!mounted) return;
      setState(() => _all = list);
    } on Object {
      if (!mounted) return;
      setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<ContactSummary> get _shown {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _all;
    return [
      for (final c in _all)
        if (c.name.toLowerCase().contains(q) ||
            (c.username ?? '').toLowerCase().contains(q) ||
            (c.phone ?? '').contains(q))
          c,
    ];
  }

  Future<void> _open(ContactSummary c, {bool secret = false}) async {
    if (_opening) return;
    setState(() => _opening = true);
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final picker = AppScope.of(context).filePicker;
    try {
      final chat = secret
          ? await widget.gateway.createSecretChat(c.userId)
          : await widget.gateway.openPrivateChat(c.userId);
      if (chat == null) throw StateError('no chat');
      if (!mounted) return;
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: SafeArea(
              child: ConversationView(
                gateway: widget.gateway,
                chat: chat,
                picker: picker,
                onBack: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
      );
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.chatLoadFailed)));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _secretMenu(ContactSummary c) async {
    final l = AppLocalizations.of(context);
    final go = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('contact-secret'),
              leading: const Icon(Icons.lock_outline),
              title: Text(l.secretChatStart),
              subtitle: Text(l.secretChatNote),
              onTap: () => Navigator.pop(context, true),
            ),
          ],
        ),
      ),
    );
    if (go == true && mounted) await _open(c, secret: true);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    Widget body;
    if (_loading && _all.isEmpty) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_failed && _all.isEmpty) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.chatLoadFailed),
            const SizedBox(height: 8),
            FilledButton(onPressed: _load, child: Text(l.tryAgain)),
          ],
        ),
      );
    } else if (_shown.isEmpty) {
      body = Center(child: Text(l.contactsEmpty));
    } else {
      body = ListView.builder(
        itemCount: _shown.length,
        itemBuilder: (context, i) {
          final c = _shown[i];
          return ListTile(
            leading: ChatAvatar(
              gateway: widget.gateway,
              title: c.name,
              fileId: c.avatarFileId,
            ),
            title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [
                if (c.username != null) '@${c.username}',
                ?c.phone,
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => unawaited(_open(c)),
            onLongPress: () => unawaited(_secretMenu(c)),
          );
        },
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: l.contactsSearch,
              isDense: true,
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        Expanded(child: body),
      ],
    );
  }
}
