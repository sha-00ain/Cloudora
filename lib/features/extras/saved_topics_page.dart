import 'package:flutter/material.dart';

import '../../domain/chat/telegram_extras.dart';
import '../../l10n/app_localizations.dart';
import 'extras_common.dart';

/// Saved Messages grouped by where the messages came from (Telegram's
/// "Saved Messages topics" / tags-by-source view).
class SavedTopicsPage extends StatelessWidget {
  const SavedTopicsPage({required this.gateway, super.key});

  final TelegramExtrasGateway gateway;

  String _title(AppLocalizations l, SavedTopic t) => switch (t.kind) {
    SavedTopicKind.myNotes => l.xstMyNotes,
    SavedTopicKind.hidden => l.xstHidden,
    SavedTopicKind.fromChat => t.title.isEmpty ? l.xstUnknown : t.title,
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.xstTitle)),
      body: AsyncBody<List<SavedTopic>>(
        load: gateway.savedTopics,
        builder: (context, topics, reload) => topics.isEmpty
            ? Center(child: Text(l.xstEmpty))
            : ListView(
                key: const Key('saved-topics'),
                children: [
                  for (final t in topics)
                    ListTile(
                      key: Key('saved-topic-${t.id}'),
                      leading: Icon(
                        t.pinned ? Icons.push_pin : Icons.bookmark_border,
                      ),
                      title: Text(_title(l, t)),
                      subtitle: Text(
                        t.lastText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => SavedTopicPage(
                              gateway: gateway,
                              topic: t,
                              title: _title(l, t),
                            ),
                          ),
                        );
                        await reload();
                      },
                      onLongPress: () async {
                        if (await runExtras(
                          context,
                          () => gateway.pinSavedTopic(t.id, !t.pinned),
                        )) {
                          await reload();
                        }
                      },
                    ),
                ],
              ),
      ),
    );
  }
}

class SavedTopicPage extends StatelessWidget {
  const SavedTopicPage({
    required this.gateway,
    required this.topic,
    required this.title,
    super.key,
  });

  final TelegramExtrasGateway gateway;
  final SavedTopic topic;
  final String title;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final m = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            key: const Key('saved-topic-delete'),
            tooltip: l.xstDelete,
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  content: Text(l.xstDeleteConfirm),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(l.cancel),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(l.xstDelete),
                    ),
                  ],
                ),
              );
              if (ok != true || !context.mounted) return;
              if (await runExtras(
                    context,
                    () => gateway.deleteSavedTopic(topic.id),
                  ) &&
                  context.mounted) {
                Navigator.pop(context);
              }
            },
          ),
        ],
      ),
      body: AsyncBody<List<SavedTopicMessage>>(
        load: () => gateway.savedTopicHistory(topic.id),
        builder: (context, items, _) => ListView(
          reverse: true,
          children: [
            for (final msg in items)
              ListTile(
                key: Key('saved-msg-${msg.id}'),
                title: Text(msg.text),
                subtitle: Text(
                  '${m.formatShortDate(msg.date)} ${m.formatTimeOfDay(TimeOfDay.fromDateTime(msg.date))}',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
