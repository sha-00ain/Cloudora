import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../domain/security/passcode_service.dart';

enum ChatListStatus { loading, ready, error }

/// State of the chat list (full edition). Pure Dart.
class ChatListController extends ChangeNotifier {
  ChatListController(this.gateway, {this.passcode});

  final ChatGateway gateway;

  /// Decides which chats are hidden from the list (null: none are).
  final PasscodeService? passcode;

  ChatListStatus status = ChatListStatus.loading;
  String query = '';

  /// Chats with unread messages are listed above the rest (after pinned).
  bool unreadFirst = false;

  /// Chats pinned on this device only. Telegram caps server-side pins, so
  /// extra pins are kept here and shown in the same place.
  Set<int> localPins = <int>{};

  /// Called after [localPins] changed so it can be saved.
  void Function(Set<int>)? onLocalPinsChanged;

  bool isPinned(ChatSummary c) => c.pinned || localPins.contains(c.id);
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
        if (!_concealed(c.id) &&
            (q.isEmpty || c.title.toLowerCase().contains(q)))
          c,
    ];
    if (selectedFolderId != null) {
      // A folder keeps Telegram's own order.
      return [
        for (final c in _folderChats)
          if (!_concealed(c.id) &&
              (q.isEmpty || c.title.toLowerCase().contains(q)))
            _byId[c.id] ?? c,
      ];
    }
    list.sort((a, b) {
      if (isPinned(a) != isPinned(b)) return isPinned(a) ? -1 : 1;
      if (unreadFirst) {
        final au = a.unread > 0 || a.markedUnread;
        final bu = b.unread > 0 || b.markedUnread;
        if (au != bu) return au ? -1 : 1;
      }
      return b.order.compareTo(a.order);
    });
    return list;
  }

  bool _concealed(int id) => passcode?.isConcealed(id) ?? false;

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

  ChatSummary? get selected =>
      selectedId == null || _concealed(selectedId!) ? null : _byId[selectedId];

  /// Unread messages in chats that are not muted (hidden chats are left out,
  /// so the badge does not give them away).
  int get totalUnread => _byId.values
      .where((c) => !c.muted && !_concealed(c.id))
      .fold(0, (a, c) => a + c.unread);

  Future<void> start() async {
    if (_sub == null) passcode?.addListener(_changed);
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
    if (!pinned && localPins.contains(chat.id)) {
      localPins = {...localPins}..remove(chat.id);
      onLocalPinsChanged?.call(localPins);
      _changed();
      if (!chat.pinned) return true;
    }
    try {
      await gateway.setPinned(chat.id, pinned);
      return true;
    } on Object {
      if (!pinned) return false;
      // Telegram refused (pin limit): keep the pin on this device.
      localPins = {...localPins, chat.id};
      onLocalPinsChanged?.call(localPins);
      _changed();
      return true;
    }
  }

  /// Moves [chat] to the archive and takes it off the list at once.
  Future<bool> archive(ChatSummary chat) async {
    try {
      await gateway.setArchived(chat.id, true);
    } on Object {
      return false;
    }
    _byId.remove(chat.id);
    _folderChats = [
      for (final c in _folderChats)
        if (c.id != chat.id) c,
    ];
    if (selectedId == chat.id) selectedId = null;
    _changed();
    return true;
  }

  /// Takes [chat] out of the archive and back into the main list.
  Future<bool> unarchive(ChatSummary chat) async {
    try {
      await gateway.setArchived(chat.id, false);
    } on Object {
      return false;
    }
    _byId[chat.id] = chat;
    _changed();
    unawaited(load());
    return true;
  }

  /// The archived chats (not kept in memory; read each time).
  Future<List<ChatSummary>?> loadArchived() async {
    try {
      final list = await gateway.archivedChats();
      return [
        for (final c in list)
          if (!_concealed(c.id)) c,
      ];
    } on Object {
      return null;
    }
  }

  void setUnreadFirst(bool value) {
    if (value == unreadFirst) return;
    unreadFirst = value;
    _changed();
  }

  /// Marks every chat with unread messages as read. Returns how many chats
  /// could not be updated.
  Future<int> markAllRead() async {
    var failed = 0;
    for (final c in _byId.values.toList()) {
      if (c.unread == 0 && !c.markedUnread) continue;
      try {
        if (c.markedUnread) await gateway.markUnread(c.id, false);
        if (c.unread > 0) {
          final page = await gateway.history(c.id, limit: 1);
          final ids = [for (final m in page) m.id];
          if (ids.isNotEmpty) await gateway.markRead(c.id, ids);
        }
      } on Object {
        failed++;
      }
    }
    return failed;
  }

  Future<bool> markUnread(ChatSummary chat, bool unread) async {
    try {
      await gateway.markUnread(chat.id, unread);
      return true;
    } on Object {
      return false;
    }
  }

  Future<bool> clearHistory(
    ChatSummary chat, {
    bool forEveryone = false,
  }) async {
    try {
      await gateway.clearHistory(chat.id, forEveryone: forEveryone);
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
    passcode?.removeListener(_changed);
    unawaited(_sub?.cancel());
    super.dispose();
  }
}
