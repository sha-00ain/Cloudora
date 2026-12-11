import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import '../files/file_picker_port.dart';
import 'conversation_view.dart';

/// The topics of a forum group. Opening one shows only that topic's messages.
class TopicsPage extends StatefulWidget {
  const TopicsPage({
    required this.gateway,
    required this.chat,
    required this.picker,
    super.key,
  });

  final ChatGateway gateway;
  final ChatSummary chat;
  final FilePickerPort picker;

  @override
  State<TopicsPage> createState() => _TopicsPageState();
}

class _TopicsPageState extends State<TopicsPage> {
  List<ForumTopic>? _topics;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final t = await widget.gateway.forumTopics(widget.chat.id);
      if (mounted) {
        setState(() {
          _topics = t;
          _failed = false;
        });
      }
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final topics = _topics;
    Widget body;
    if (_failed) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.topicsFailed),
            const SizedBox(height: 8),
            FilledButton(onPressed: _load, child: Text(l.tryAgain)),
          ],
        ),
      );
    } else if (topics == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (topics.isEmpty) {
      body = Center(child: Text(l.topicsEmpty, key: const Key('topics-empty')));
    } else {
      body = ListView(
        children: [
          for (final t in topics)
            ListTile(
              key: Key('topic-${t.id}'),
              leading: Icon(t.general ? Icons.tag : Icons.forum_outlined),
              title: Text(t.title),
              trailing: t.unread > 0 ? Badge(label: Text('${t.unread}')) : null,
              onTap: () => unawaited(
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (ctx) => Scaffold(
                      body: SafeArea(
                        child: ConversationView(
                          gateway: widget.gateway,
                          chat: widget.chat,
                          picker: widget.picker,
                          topic: t,
                          onBack: () => Navigator.of(ctx).pop(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.topicsTitle)),
      body: body,
    );
  }
}
