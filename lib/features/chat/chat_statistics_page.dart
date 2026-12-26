import 'package:flutter/material.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';

/// Summary statistics of a group or channel (members, views, shares...).
class ChatStatisticsPage extends StatefulWidget {
  const ChatStatisticsPage({
    required this.gateway,
    required this.chat,
    super.key,
  });

  final ChatGateway gateway;
  final ChatSummary chat;

  @override
  State<ChatStatisticsPage> createState() => _ChatStatisticsPageState();
}

class _ChatStatisticsPageState extends State<ChatStatisticsPage> {
  List<StatRow>? _rows;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.gateway.chatStatistics(widget.chat.id);
      if (mounted) setState(() => _rows = r);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  static String _label(AppLocalizations l, String key) => switch (key) {
    'member_count' => l.statMembers,
    'message_count' => l.statMessages,
    'viewer_count' => l.statViewers,
    'sender_count' => l.statSenders,
    'mean_message_view_count' => l.statMeanViews,
    'mean_message_share_count' => l.statMeanShares,
    'mean_message_reaction_count' => l.statMeanReactions,
    'mean_story_view_count' => l.statStoryViews,
    'mean_story_share_count' => l.statStoryShares,
    'mean_story_reaction_count' => l.statStoryReactions,
    _ => key.replaceAll('_', ' '),
  };

  static String _num(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final rows = _rows;
    return Scaffold(
      appBar: AppBar(title: Text(l.statTitle)),
      body: _failed
          ? Center(child: Text(l.statUnavailable))
          : rows == null
          ? const Center(child: CircularProgressIndicator())
          : rows.isEmpty
          ? Center(child: Text(l.statUnavailable))
          : ListView(
              children: [
                for (final r in rows)
                  ListTile(
                    key: Key('stat-${r.key}'),
                    title: Text(_label(l, r.key)),
                    subtitle: Text(l.statPrevious(_num(r.previous))),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _num(r.value),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${r.growth >= 0 ? '+' : ''}${r.growth.toStringAsFixed(1)}%',
                          style: TextStyle(
                            color: r.growth >= 0
                                ? Colors.green
                                : Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
