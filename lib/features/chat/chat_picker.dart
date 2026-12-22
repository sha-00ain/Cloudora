import 'package:flutter/material.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'chat_labels.dart';
import 'chat_media.dart';

/// Lets the user pick one of their chats (for example to forward to).
Future<ChatSummary?> pickChat(
  BuildContext context,
  ChatGateway gateway, {
  int? exclude,
}) => showDialog<ChatSummary>(
  context: context,
  builder: (_) => _ChatPickerDialog(gateway: gateway, exclude: exclude),
);

class _ChatPickerDialog extends StatefulWidget {
  const _ChatPickerDialog({required this.gateway, this.exclude});

  final ChatGateway gateway;
  final int? exclude;

  @override
  State<_ChatPickerDialog> createState() => _ChatPickerDialogState();
}

class _ChatPickerDialogState extends State<_ChatPickerDialog> {
  List<ChatSummary>? _chats;
  var _failed = false;
  var _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await widget.gateway.loadChats();
      if (mounted) setState(() => _chats = list);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final c in _chats ?? const <ChatSummary>[])
        if (c.id != widget.exclude &&
            c.canSend &&
            (q.isEmpty || c.title.toLowerCase().contains(q)))
          c,
    ];
    return AlertDialog(
      title: Text(l.chatForwardTo),
      content: SizedBox(
        width: 360,
        height: 420,
        child: Column(
          children: [
            TextField(
              key: const Key('picker-search'),
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: l.chatSearch,
                isDense: true,
              ),
            ),
            Expanded(
              child: _failed
                  ? Center(child: Text(l.chatLoadFailed))
                  : _chats == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      children: [
                        for (final c in shown)
                          ListTile(
                            key: Key('picker-chat-${c.id}'),
                            leading: ChatAvatar(
                              gateway: widget.gateway,
                              title: chatTitle(l, c),
                              fileId: c.avatarFileId,
                              radius: 18,
                            ),
                            title: Text(
                              chatTitle(l, c),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => Navigator.pop(context, c),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
      ],
    );
  }
}
