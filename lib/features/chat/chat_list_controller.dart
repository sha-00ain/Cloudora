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

  /// The user's folders; `selectedFolderId == null` means "All chats".
  List<ChatFolder> folders = const [];
  int? selectedFolderId;
  ChatListStatus folderStatus = ChatListStatus.ready;
  List<ChatSummary> _folderChats = const [];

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
    if (selectedFolderId != null) {
      // A folder keeps Telegram's own order.
      return [
        for (final c in _folderChats)
          if (q.isEmpty || c.title.toLowerCase().contains(q)) _byId[c.id] ?? c,
      ];
    }
    list.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.order.compareTo(a.order);
    });
    return list;
  }

  /// Picks a folder (or `null` for all chats) and loads its chats.
  Future<void> selectFolder(int? id) async {
    if (id == selectedFolderId) return;
    selectedFolderId = id;
    selectedId = null;
    if (id == null) {
      _folderChats = const [];
      folderStatus = ChatListStatus.ready;
      _changed();
      return;
    }
    folderStatus = ChatListStatus.loading;
    _folderChats = const [];
    _changed();
    try {
      final list = await gateway.loadFolderChats(id);
      if (selectedFolderId != id) return; // the user moved on
      _folderChats = list;
      folderStatus = ChatListStatus.ready;
    } on Object {
      if (selectedFolderId != id) return;
      folderStatus = ChatListStatus.error;
    }
    _changed();
  }

  ChatSummary? get selected => selectedId == null ? null : _byId[selectedId];

  /// Unread messages in chats that are not muted.
  int get totalUnread =>
      _byId.values.where((c) => !c.muted).fold(0, (a, c) => a + c.unread);

  Future<void> start() async {
    _sub ??= gateway.events.listen(_onEvent);
    folders = gateway.folders;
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

  /// Mutes [chat] for [muteFor] (`null` unmutes). False when Telegram refused.
  Future<bool> setMuted(ChatSummary chat, Duration? muteFor) async {
    try {
      await gateway.setMuted(chat.id, muteFor);
      return true;
    } on Object {
      return false;
    }
  }

  /// Pins or unpins [chat]. False when Telegram refused (for example because
  /// too many chats are pinned).
  Future<bool> setPinned(ChatSummary chat, bool pinned) async {
    try {
      await gateway.setPinned(chat.id, pinned);
      return true;
    } on Object {
      return false;
    }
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
    if (e is ChatFoldersChanged) {
      folders = e.folders;
      // The open folder was deleted: back to all chats.
      if (selectedFolderId != null &&
          !folders.any((f) => f.id == selectedFolderId)) {
        selectedFolderId = null;
        _folderChats = const [];
      }
      _changed();
    } else if (e is ChatChanged) {
      // Keep folder rows fresh as well.
      final i = _folderChats.indexWhere((c) => c.id == e.chat.id);
      if (i >= 0) {
        _folderChats = [..._folderChats]..[i] = e.chat;
      }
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
