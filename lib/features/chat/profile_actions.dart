import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'chat_picker.dart';

/// Result of the "mute for…" choice: `null` duration means unmute.
typedef MuteChoice = ({Duration? duration});

const _foreverMute = Duration(days: 3650);

/// Asks how long to mute a chat (or offers to unmute it). Returns `null`
/// when the user dismissed the dialog.
Future<MuteChoice?> askMuteDuration(
  BuildContext context, {
  required bool muted,
}) {
  final l = AppLocalizations.of(context);
  return showDialog<MuteChoice>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(l.chatMute),
      children: [
        if (muted)
          SimpleDialogOption(
            key: const Key('mute-choice-off'),
            onPressed: () => Navigator.pop(context, (duration: null)),
            child: Text(l.chatUnmute),
          )
        else ...[
          for (final (key, label, d) in [
            ('1h', l.chatMute1h, const Duration(hours: 1)),
            ('8h', l.chatMute8h, const Duration(hours: 8)),
            ('2d', l.chatMute2d, const Duration(days: 2)),
            ('forever', l.chatMuteForever, _foreverMute),
          ])
            SimpleDialogOption(
              key: Key('mute-choice-$key'),
              onPressed: () => Navigator.pop(context, (duration: d)),
              child: Text(label),
            ),
        ],
      ],
    ),
  );
}

Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  bool danger = true,
}) async {
  final l = AppLocalizations.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          key: const Key('confirm-cancel'),
          onPressed: () => Navigator.pop(context, false),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('confirm-ok'),
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                )
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// "Delete chat": asks, then removes the chat from the list. Returns whether
/// it was deleted.
Future<bool> deleteChatFlow(
  BuildContext context,
  ChatGateway gateway,
  ChatSummary chat,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final ok = await confirmAction(
    context,
    title: l.chatRemoveTitle,
    body: l.chatRemoveBody,
    action: l.chatDeleteAction,
  );
  if (!ok) return false;
  try {
    await gateway.deleteChat(chat.id);
    return true;
  } on Object {
    messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
    return false;
  }
}

/// "Clear history" from a profile page.
Future<void> clearHistoryFlow(
  BuildContext context,
  ChatGateway gateway,
  ChatSummary chat,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final ok = await confirmAction(
    context,
    title: l.chatClearTitle,
    body: l.chatClearBody,
    action: l.chatClearHistory,
  );
  if (!ok) return;
  try {
    await gateway.clearHistory(chat.id);
    messenger.showSnackBar(SnackBar(content: Text(l.chatCleared)));
  } on Object {
    messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
  }
}

/// Picks a chat and sends it a person's contact card.
Future<void> shareContactFlow(
  BuildContext context,
  ChatGateway gateway,
  int userId,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final target = await pickChat(context, gateway);
  if (target == null) return;
  try {
    await gateway.shareContact(target.id, userId);
    messenger.showSnackBar(SnackBar(content: Text(l.contactShared)));
  } on Object {
    messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
  }
}

/// Asks for a first and last name; `null` when cancelled.
Future<(String, String)?> askContactName(
  BuildContext context, {
  String first = '',
  String last = '',
}) {
  return showDialog<(String, String)>(
    context: context,
    builder: (context) => _ContactNameDialog(first: first, last: last),
  );
}

class _ContactNameDialog extends StatefulWidget {
  const _ContactNameDialog({required this.first, required this.last});

  final String first;
  final String last;

  @override
  State<_ContactNameDialog> createState() => _ContactNameDialogState();
}

class _ContactNameDialogState extends State<_ContactNameDialog> {
  late final _first = TextEditingController(text: widget.first);
  late final _last = TextEditingController(text: widget.last);

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.contactEdit),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('contact-first'),
            controller: _first,
            autofocus: true,
            decoration: InputDecoration(labelText: l.contactNameFirst),
          ),
          TextField(
            key: const Key('contact-last'),
            controller: _last,
            decoration: InputDecoration(labelText: l.contactNameLast),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const Key('contact-name-save'),
          onPressed: () {
            final f = _first.text.trim();
            if (f.isEmpty) return;
            Navigator.pop(context, (f, _last.text.trim()));
          },
          child: Text(l.contactSave),
        ),
      ],
    );
  }
}
