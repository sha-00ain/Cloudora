import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../l10n/app_localizations.dart';
import 'chat_labels.dart';

/// Search inside one chat. Results can be copied; tapping a result with a
/// file opens it.
class ChatSearchPage extends StatefulWidget {
  const ChatSearchPage({
    required this.gateway,
    required this.chat,
    required this.onOpen,
    super.key,
  });

  final ChatGateway gateway;
  final ChatSummary chat;
  final void Function(ChatMessage message) onOpen;

  @override
  State<ChatSearchPage> createState() => _ChatSearchPageState();
}

class _ChatSearchPageState extends State<ChatSearchPage> {
  List<ChatMessage> _results = const [];
  var _loading = false;
  var _failed = false;
  var _searched = false;
  Timer? _debounce;
  var _generation = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _run(text));
  }

  Future<void> _run(String text) async {
    final mine = ++_generation;
    if (text.trim().isEmpty) {
      setState(() {
        _results = const [];
        _searched = false;
        _failed = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final found = await widget.gateway.search(widget.chat.id, text.trim());
      if (!mounted || mine != _generation) return;
      setState(() {
        _results = found;
        _searched = true;
      });
    } on Object {
      if (!mounted || mine != _generation) return;
      setState(() => _failed = true);
    } finally {
      if (mounted && mine == _generation) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    Widget body;
    if (_failed) {
      body = Center(child: Text(l.chatLoadFailed));
    } else if (_searched && _results.isEmpty && !_loading) {
      body = Center(child: Text(l.chatSearchNone));
    } else {
      body = ListView.builder(
        itemCount: _results.length,
        itemBuilder: (context, i) {
          final m = _results[i];
          final text = m.text.isNotEmpty ? m.text : (m.attachment?.name ?? '');
          return ListTile(
            title: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              '${m.outgoing ? l.chatYou : m.senderName} · '
              '${formatDayHeader(l, m.date)} ${formatClock(m.date)}',
            ),
            onTap: m.attachment == null ? null : () => widget.onOpen(m),
          );
        },
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          onChanged: _onChanged,
          decoration: InputDecoration(
            hintText: l.chatSearchInChat,
            border: InputBorder.none,
          ),
        ),
        bottom: _loading
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: body,
    );
  }
}
