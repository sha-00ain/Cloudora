import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../domain/chat/telegram_link.dart';
import '../../l10n/app_localizations.dart';
import 'conversation_view.dart';

/// Opens a t.me link inside the app, like the official client: a chat the
/// account is in opens straight away; otherwise a small sheet offers to join
/// (or to send a join request when an admin has to approve).
Future<void> openTelegramLink(
  BuildContext context,
  ChatGateway gateway,
  TelegramLink link,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  final picker = AppScope.of(context).filePicker;

  Future<void> openChat(ChatSummary chat) => navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        body: SafeArea(
          child: ConversationView(
            key: ValueKey(chat.id),
            gateway: gateway,
            chat: chat,
            picker: picker,
            onBack: () => Navigator.of(context).pop(),
          ),
        ),
      ),
    ),
  );

  messenger.showSnackBar(
    SnackBar(
      content: Text(l.linkOpening),
      duration: const Duration(seconds: 1),
    ),
  );
  final LinkChatInfo? info;
  try {
    info = await gateway.inspectLink(link);
  } on Object {
    messenger.showSnackBar(SnackBar(content: Text(l.chatLoadFailed)));
    return;
  }
  if (info == null) {
    messenger.showSnackBar(SnackBar(content: Text(l.linkNotFound)));
    return;
  }
  final chat = info.chat;
  if (chat != null && (info.isMember || !info.isPublic)) {
    await openChat(chat);
    return;
  }
  if (!context.mounted) return;
  final choice = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(info!.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              [
                info.isChannel ? l.linkChannel : l.linkGroup,
                if (info.memberCount > 0) l.linkMembers(info.memberCount),
              ].join(' · '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (info.description.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                info.description,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                if (chat != null)
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('link-view'),
                      onPressed: () => Navigator.pop(context, 'view'),
                      child: Text(l.linkView),
                    ),
                  ),
                if (chat != null) const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const Key('link-join'),
                    onPressed: () => Navigator.pop(context, 'join'),
                    child: Text(
                      info.needsRequest ? l.linkRequestJoin : l.linkJoin,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  if (choice == 'view' && chat != null) {
    await openChat(chat);
  } else if (choice == 'join') {
    try {
      final (outcome, joined) = await gateway.joinFromLink(link);
      if (outcome == JoinOutcome.requested) {
        messenger.showSnackBar(SnackBar(content: Text(l.linkRequestSent)));
      } else if (joined != null) {
        await openChat(joined);
      }
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.linkJoinFailed)));
    }
  }
}
