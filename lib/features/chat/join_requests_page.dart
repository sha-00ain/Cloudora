import 'package:flutter/material.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';

/// Approve or decline the people waiting to join a group or channel.
class JoinRequestsPage extends StatefulWidget {
  const JoinRequestsPage({
    required this.gateway,
    required this.chat,
    super.key,
  });

  final ChatGateway gateway;
  final ChatSummary chat;

  @override
  State<JoinRequestsPage> createState() => _JoinRequestsPageState();
}

class _JoinRequestsPageState extends State<JoinRequestsPage> {
  List<JoinRequest>? _items;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.gateway.joinRequests(widget.chat.id);
      if (mounted) setState(() => _items = r);
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _decide(JoinRequest r, bool approve) async {
    try {
      await widget.gateway.processJoinRequest(
        widget.chat.id,
        r.userId,
        approve: approve,
      );
      if (mounted) {
        setState(
          () => _items = [
            for (final i in _items ?? <JoinRequest>[])
              if (i.userId != r.userId) i,
          ],
        );
      }
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final items = _items;
    return Scaffold(
      appBar: AppBar(title: Text(l.joinRequestsTitle)),
      body: _error != null
          ? Center(child: Text('$_error'))
          : items == null
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
          ? Center(child: Text(l.joinRequestsEmpty))
          : ListView(
              children: [
                for (final r in items)
                  ListTile(
                    key: Key('join-${r.userId}'),
                    leading: CircleAvatar(
                      child: Text(
                        r.name.isEmpty ? '?' : r.name.characters.first,
                      ),
                    ),
                    title: Text(r.name),
                    subtitle: r.bio.isEmpty
                        ? null
                        : Text(
                            r.bio,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: Key('join-no-${r.userId}'),
                          tooltip: l.joinDecline,
                          icon: const Icon(Icons.close),
                          onPressed: () => _decide(r, false),
                        ),
                        IconButton(
                          key: Key('join-yes-${r.userId}'),
                          tooltip: l.joinApprove,
                          icon: const Icon(Icons.check),
                          onPressed: () => _decide(r, true),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
