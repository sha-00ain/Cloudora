import 'package:flutter/material.dart';

import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'conversation_controller.dart';

/// Formats a send time with the device's date and time conventions.
String formatScheduleTime(BuildContext context, DateTime at) {
  final m = MaterialLocalizations.of(context);
  final local = at.toLocal();
  return '${m.formatMediumDate(local)} ${m.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

/// The messages waiting to be sent in one chat, with delete.
class ScheduledPage extends StatefulWidget {
  const ScheduledPage({required this.controller, super.key});

  final ConversationController controller;

  @override
  State<ScheduledPage> createState() => _ScheduledPageState();
}

class _ScheduledPageState extends State<ScheduledPage> {
  ConversationController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.loadScheduled();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.chatScheduledTitle)),
      body: ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          if (c.scheduledLoading && c.scheduledMessages.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (c.scheduledFailed && c.scheduledMessages.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l.chatLoadFailed),
                  TextButton(
                    onPressed: c.loadScheduled,
                    child: Text(l.tryAgain),
                  ),
                ],
              ),
            );
          }
          if (c.scheduledMessages.isEmpty) {
            return Center(
              child: Text(
                l.chatScheduledEmpty,
                key: const Key('scheduled-empty'),
              ),
            );
          }
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  l.chatScheduledNote,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final m in c.scheduledMessages) _tile(context, l, m),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, AppLocalizations l, ScheduledMessage m) {
    return ListTile(
      key: Key('scheduled-${m.id}'),
      leading: const Icon(Icons.schedule),
      title: Text(
        m.text.isEmpty ? l.chatScheduledMedia : m.text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(formatScheduleTime(context, m.sendAt)),
      trailing: IconButton(
        key: Key('scheduled-delete-${m.id}'),
        tooltip: l.chatDelete,
        icon: const Icon(Icons.delete_outline),
        onPressed: () => c.deleteScheduled(m),
      ),
    );
  }
}
