import 'package:flutter/material.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'chat_labels.dart';
import 'chat_list_controller.dart';
import 'chat_media.dart';

/// Chats the user moved to the archive. Opening one works as usual; the
/// button on the right moves it back to the main list.
class ArchivedChatsPage extends StatefulWidget {
  const ArchivedChatsPage({
    required this.controller,
    required this.gateway,
    required this.onOpen,
    super.key,
  });

  final ChatListController controller;
  final ChatGateway gateway;
  final ValueChanged<ChatSummary> onOpen;

  @override
  State<ArchivedChatsPage> createState() => _ArchivedChatsPageState();
}

class _ArchivedChatsPageState extends State<ArchivedChatsPage> {
  List<ChatSummary>? _chats;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await widget.controller.loadArchived();
    if (!mounted) return;
    setState(() {
      _chats = list;
      _failed = list == null;
    });
  }

  Future<void> _restore(ChatSummary c) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (await widget.controller.unarchive(c)) {
      if (!mounted) return;
      setState(
        () => _chats = [
          for (final x in _chats ?? const <ChatSummary>[])
            if (x.id != c.id) x,
        ],
      );
    } else {
      messenger.showSnackBar(SnackBar(content: Text(l.chatActionFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final chats = _chats;
    Widget body;
    if (_failed) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.chatLoadFailed),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () {
                setState(() => _failed = false);
                _load();
              },
              child: Text(l.tryAgain),
            ),
          ],
        ),
      );
    } else if (chats == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (chats.isEmpty) {
      body = Center(
        child: Text(l.chatArchivedEmpty, key: const Key('archived-empty')),
      );
    } else {
      body = ListView(
        children: [
          for (final c in chats)
            ListTile(
              key: Key('archived-${c.id}'),
              leading: ChatAvatar(
                gateway: widget.gateway,
                title: chatTitle(l, c),
                fileId: c.avatarFileId,
              ),
              title: Text(
                chatTitle(l, c),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                lastMessageLabel(l, c),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () {
                Navigator.of(context).pop();
                widget.onOpen(c);
              },
              trailing: IconButton(
                key: Key('unarchive-${c.id}'),
                tooltip: l.chatUnarchive,
                icon: const Icon(Icons.unarchive_outlined),
                onPressed: () => _restore(c),
              ),
            ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.chatArchivedTitle)),
      body: body,
    );
  }
}
