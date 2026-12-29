import 'package:flutter/material.dart';

import '../../domain/chat/telegram_extras.dart';
import '../../l10n/app_localizations.dart';
import 'extras_common.dart';

/// Telegram quick replies: named sets of messages sent with one tap.
class QuickRepliesPage extends StatelessWidget {
  const QuickRepliesPage({required this.gateway, super.key});

  final TelegramExtrasGateway gateway;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.xqrTitle)),
      body: AsyncBody<List<QuickReply>>(
        load: gateway.quickReplies,
        builder: (context, list, reload) => ListView(
          key: const Key('qr-list'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                l.xqrHint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            ListTile(
              key: const Key('qr-new'),
              leading: const Icon(Icons.add),
              title: Text(l.xqrNew),
              onTap: () async {
                final name = await askText(context, title: l.xqrName);
                if (name == null || name.isEmpty || !context.mounted) return;
                final text = await askText(
                  context,
                  title: l.xqrText,
                  maxLines: 4,
                );
                if (text == null || text.isEmpty || !context.mounted) return;
                if (await runExtras(
                  context,
                  () => gateway.createQuickReply(name, text),
                )) {
                  await reload();
                }
              },
            ),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Center(child: Text(l.xqrEmpty)),
              ),
            for (final q in list)
              ListTile(
                key: Key('qr-${q.id}'),
                leading: const Icon(Icons.bolt_outlined),
                title: Text('/${q.name}'),
                subtitle: Text(
                  q.firstText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(l.xqrCount(q.count)),
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          QuickReplyPage(gateway: gateway, reply: q),
                    ),
                  );
                  await reload();
                },
              ),
          ],
        ),
      ),
    );
  }
}

class QuickReplyPage extends StatelessWidget {
  const QuickReplyPage({required this.gateway, required this.reply, super.key});

  final TelegramExtrasGateway gateway;
  final QuickReply reply;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AsyncBody<List<QuickReplyItem>>(
      load: () => gateway.quickReplyMessages(reply.id),
      builder: (context, items, reload) => Scaffold(
        appBar: AppBar(
          title: Text('/${reply.name}'),
          actions: [
            IconButton(
              key: const Key('qr-rename'),
              tooltip: l.renameLabel,
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final name = await askText(
                  context,
                  title: l.xqrName,
                  initial: reply.name,
                );
                if (name == null || name.isEmpty || !context.mounted) return;
                if (await runExtras(
                      context,
                      () => gateway.renameQuickReply(reply.id, name),
                    ) &&
                    context.mounted) {
                  Navigator.pop(context);
                }
              },
            ),
            IconButton(
              key: const Key('qr-delete'),
              tooltip: l.xqrDelete,
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await runExtras(
                      context,
                      () => gateway.deleteQuickReply(reply.id),
                    ) &&
                    context.mounted) {
                  Navigator.pop(context);
                }
              },
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          key: const Key('qr-add-message'),
          tooltip: l.xqrAdd,
          onPressed: () async {
            final text = await askText(context, title: l.xqrText, maxLines: 4);
            if (text == null || text.isEmpty || !context.mounted) return;
            if (await runExtras(
              context,
              () => gateway.addQuickReplyText(reply.name, text),
            )) {
              await reload();
            }
          },
          child: const Icon(Icons.add),
        ),
        body: ListView(
          children: [
            for (final m in items)
              ListTile(
                key: Key('qr-msg-${m.id}'),
                title: Text(m.text),
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () async {
                    if (await runExtras(
                      context,
                      () => gateway.deleteQuickReplyMessage(reply.id, m.id),
                    )) {
                      await reload();
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet that lets the user pick a quick reply to send into [chatId].
Future<void> showQuickReplyPicker(
  BuildContext context,
  TelegramExtrasGateway gateway,
  int chatId,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final picked = await showModalBottomSheet<QuickReply>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: AsyncBody<List<QuickReply>>(
        load: gateway.quickReplies,
        builder: (context, list, _) => list.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text(l.xqrEmpty),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final q in list)
                    ListTile(
                      key: Key('qr-pick-${q.id}'),
                      leading: const Icon(Icons.bolt_outlined),
                      title: Text('/${q.name}'),
                      subtitle: Text(
                        q.firstText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.pop(context, q),
                    ),
                ],
              ),
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  if (await runExtras(
    context,
    () => gateway.sendQuickReply(chatId, picked.id),
  )) {
    messenger.showSnackBar(SnackBar(content: Text(l.xqrSent)));
  }
}
