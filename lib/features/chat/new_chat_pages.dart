import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'chat_media.dart';

/// Multi-select list of the user's contacts. Pops with the chosen user ids.
class ContactPickerPage extends StatefulWidget {
  const ContactPickerPage({
    required this.gateway,
    required this.title,
    required this.actionLabel,
    this.excludeUserIds = const {},
    super.key,
  });

  final ChatGateway gateway;
  final String title;
  final String actionLabel;
  final Set<int> excludeUserIds;

  @override
  State<ContactPickerPage> createState() => _ContactPickerPageState();
}

class _ContactPickerPageState extends State<ContactPickerPage> {
  List<ContactSummary> _all = const [];
  final _picked = <int>{};
  var _loading = true;
  var _failed = false;
  var _query = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final list = await widget.gateway.contacts();
      if (mounted) setState(() => _all = list);
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final c in _all)
        if (!widget.excludeUserIds.contains(c.userId) &&
            (q.isEmpty ||
                c.name.toLowerCase().contains(q) ||
                (c.username ?? '').toLowerCase().contains(q)))
          c,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          TextButton(
            key: const Key('picker-done'),
            onPressed: _picked.isEmpty
                ? null
                : () => Navigator.pop(context, _picked.toList()),
            child: Text('${widget.actionLabel} (${_picked.length})'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: l.chatSearch,
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _failed
                ? Center(child: Text(l.chatLoadFailed))
                : ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final c = shown[i];
                      return CheckboxListTile(
                        key: Key('picker-${c.userId}'),
                        value: _picked.contains(c.userId),
                        onChanged: (v) => setState(() {
                          if (v ?? false) {
                            _picked.add(c.userId);
                          } else {
                            _picked.remove(c.userId);
                          }
                        }),
                        secondary: ChatAvatar(
                          gateway: widget.gateway,
                          title: c.name,
                          fileId: c.avatarFileId,
                          radius: 18,
                        ),
                        title: Text(c.name),
                        subtitle: c.username == null
                            ? null
                            : Text('@${c.username}'),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

Future<String?> _askText(
  BuildContext context, {
  required String title,
  required String hint,
  required String action,
  String? secondHint,
  void Function(String second)? onSecond,
  Key? fieldKey,
}) => showDialog<String>(
  context: context,
  builder: (context) => _TextDialog(
    title: title,
    hint: hint,
    action: action,
    secondHint: secondHint,
    onSecond: onSecond,
    fieldKey: fieldKey,
  ),
);

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.hint,
    required this.action,
    this.secondHint,
    this.onSecond,
    this.fieldKey,
  });

  final String title;
  final String hint;
  final String action;
  final String? secondHint;
  final void Function(String second)? onSecond;
  final Key? fieldKey;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  final _a = TextEditingController();
  final _b = TextEditingController();

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: widget.fieldKey ?? const Key('new-text'),
            controller: _a,
            autofocus: true,
            decoration: InputDecoration(labelText: widget.hint),
          ),
          if (widget.secondHint != null)
            TextField(
              key: const Key('new-text-2'),
              controller: _b,
              maxLines: 3,
              decoration: InputDecoration(labelText: widget.secondHint),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('new-text-ok'),
          onPressed: () {
            final t = _a.text.trim();
            if (t.isEmpty) return;
            widget.onSecond?.call(_b.text.trim());
            Navigator.pop(context, t);
          },
          child: Text(widget.action),
        ),
      ],
    );
  }
}

/// New group: pick people, name it, create. Returns the new chat.
Future<ChatSummary?> newGroupFlow(
  BuildContext context,
  ChatGateway gateway,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final ids = await Navigator.of(context).push<List<int>>(
    MaterialPageRoute(
      builder: (_) => ContactPickerPage(
        gateway: gateway,
        title: l.newGroup,
        actionLabel: l.next,
      ),
    ),
  );
  if (ids == null || ids.isEmpty || !context.mounted) return null;
  final title = await _askText(
    context,
    title: l.newGroup,
    hint: l.groupTitleHint,
    action: l.create,
  );
  if (title == null) return null;
  try {
    return await gateway.createGroup(title, ids);
  } on Object {
    messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
    return null;
  }
}

Future<ChatSummary?> newChannelFlow(
  BuildContext context,
  ChatGateway gateway,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  var description = '';
  final title = await _askText(
    context,
    title: l.newChannel,
    hint: l.groupTitleHint,
    action: l.create,
    secondHint: l.channelDescHint,
    onSecond: (v) => description = v,
  );
  if (title == null) return null;
  try {
    return await gateway.createChannel(title, description);
  } on Object {
    messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
    return null;
  }
}

Future<ChatSummary?> joinLinkFlow(
  BuildContext context,
  ChatGateway gateway,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final link = await _askText(
    context,
    title: l.joinByLink,
    hint: l.inviteLinkHint,
    action: l.join,
  );
  if (link == null) return null;
  try {
    return await gateway.joinByLink(link);
  } on Object {
    messenger.showSnackBar(SnackBar(content: Text(l.joinFailed)));
    return null;
  }
}
