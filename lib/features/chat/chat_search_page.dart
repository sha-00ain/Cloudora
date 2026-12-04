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
  var _filter = MessageFilter.all;
  var _text = '';

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged(String text) {
    _text = text;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _run(text));
  }

  Future<void> _run(String text) async {
    final mine = ++_generation;
    if (text.trim().isEmpty && _filter == MessageFilter.all) {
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
      final found = await widget.gateway.search(
        widget.chat.id,
        text.trim(),
        filter: _filter,
      );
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

  String _filterLabel(AppLocalizations l, MessageFilter f) => switch (f) {
    MessageFilter.all => l.chatFilterAll,
    MessageFilter.photos => l.chatFilterPhotos,
    MessageFilter.videos => l.chatFilterVideos,
    MessageFilter.files => l.chatFilterFiles,
    MessageFilter.audio => l.chatFilterAudio,
    MessageFilter.links => l.chatFilterLinks,
  };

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
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(52),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final f in MessageFilter.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          key: Key('search-filter-${f.name}'),
                          label: Text(_filterLabel(l, f)),
                          selected: _filter == f,
                          onSelected: (_) {
                            setState(() => _filter = f);
                            unawaited(_run(_text));
                          },
                        ),
                      ),
                  ],
                ),
              ),
              if (_loading)
                const SizedBox(height: 4, child: LinearProgressIndicator())
              else
                const SizedBox(height: 4),
            ],
          ),
        ),
      ),
      body: body,
    );
  }
}
