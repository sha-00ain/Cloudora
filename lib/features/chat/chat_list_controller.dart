import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';

enum ChatListStatus { loading, ready, error }

/// State of the chat list (full edition). Pure Dart.
class ChatListController extends ChangeNotifier {
  ChatListController(this.gateway);

  final ChatGateway gateway;

  ChatListStatus status = ChatListStatus.loading;
  String query = '';
  int? selectedId;

  final _byId = <int, ChatSummary>{};
  StreamSubscription<ChatEvent>? _sub;
  var _disposed = false;

  /// Chats matching the search, pinned first, newest activity first.
  List<ChatSummary> get chats {
    final q = query.trim().toLowerCase();
    final list = [
      for (final c in _byId.values)
        if (q.isEmpty || c.title.toLowerCase().contains(q)) c,
    ];
    list.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.order.compareTo(a.order);
    });
    return list;
  }

  ChatSummary? get selected => selectedId == null ? null : _byId[selectedId];

  /// Unread messages in chats that are not muted.
  int get totalUnread =>
      _byId.values.where((c) => !c.muted).fold(0, (a, c) => a + c.unread);

  Future<void> start() async {
    _sub ??= gateway.events.listen(_onEvent);
    await load();
  }

  Future<void> load() async {
    status = ChatListStatus.loading;
    _changed();
    try {
      final list = await gateway.loadChats();
      for (final c in list) {
        _byId[c.id] = c;
      }
      status = ChatListStatus.ready;
    } on Object {
      status = ChatListStatus.error;
    }
    _changed();
  }

  void setQuery(String value) {
    query = value;
    _changed();
  }

  void select(int? id) {
    selectedId = id;
    _changed();
  }

  void _onEvent(ChatEvent e) {
    if (e is ChatChanged) {
      _byId[e.chat.id] = e.chat;
      _changed();
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_sub?.cancel());
    super.dispose();
  }
}
