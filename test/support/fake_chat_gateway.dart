import 'dart:async';

import 'package:cloudora/domain/chat/chat_gateway.dart';
import 'package:cloudora/domain/chat/chat_models.dart';

ChatSummary summary(
  int id, {
  String title = 'Chat',
  int order = 1,
  int unread = 0,
  bool pinned = false,
  bool muted = false,
  bool canSend = true,
}) => ChatSummary(
  id: id,
  title: title,
  kind: ChatKind.person,
  lastKind: MessageKind.text,
  lastText: 'hi',
  lastDate: DateTime(2026, 1, 1),
  unread: unread,
  muted: muted,
  pinned: pinned,
  order: order,
  avatarFileId: null,
  canSend: canSend,
);

ChatMessage message(
  int id, {
  int chatId = 1,
  bool outgoing = false,
  String text = 'hello',
  int day = 1,
}) => ChatMessage(
  id: id,
  chatId: chatId,
  senderName: 'Ann',
  outgoing: outgoing,
  date: DateTime(2026, 1, day, 12, id),
  kind: MessageKind.text,
  text: text,
);

/// In-memory [ChatGateway] that records calls.
class FakeChatGateway implements ChatGateway {
  final controller = StreamController<ChatEvent>.broadcast();
  List<ChatSummary> chats = [];
  List<ChatMessage> pages = []; // newest first
  bool failHistory = false;
  bool failSend = false;
  final read = <int>[];
  final deleted = <int>[];
  final sent = <String>[];
  var opened = 0;
  var closed = 0;
  var nextId = 1000;

  @override
  Stream<ChatEvent> get events => controller.stream;

  @override
  List<ChatFolder> folders = [];
  final folderChats = <int, List<ChatSummary>>{};
  final folderLoads = <int>[];

  @override
  Future<List<ChatSummary>> loadFolderChats(int folderId) async {
    folderLoads.add(folderId);
    return [...?folderChats[folderId]];
  }

  @override
  Future<List<ChatSummary>> loadChats() async => chats;

  List<ContactSummary> contactList = [];

  @override
  Future<List<ContactSummary>> contacts() async => contactList;

  @override
  Future<ChatSummary?> openPrivateChat(int userId) async =>
      summary(userId, title: 'User $userId');

  @override
  Future<void> open(int chatId) async => opened++;

  @override
  Future<void> close(int chatId) async => closed++;

  @override
  Future<List<ChatMessage>> history(
    int chatId, {
    int beforeMessageId = 0,
    int limit = 40,
  }) async {
    if (failHistory) throw StateError('offline');
    final older = beforeMessageId == 0
        ? pages
        : pages.where((m) => m.id < beforeMessageId).toList();
    return older.take(limit).toList();
  }

  @override
  Future<ChatMessage> sendText(
    int chatId,
    String text, {
    int? replyTo,
  }) async {
    if (failSend) throw StateError('no');
    sent.add(text);
    return message(nextId++, chatId: chatId, outgoing: true, text: text);
  }

  @override
  Future<ChatMessage> sendFile(
    int chatId,
    String path, {
    String caption = '',
    int? replyTo,
  }) async {
    if (failSend) throw StateError('no');
    sent.add(path);
    return message(nextId++, chatId: chatId, outgoing: true, text: path);
  }

  var failEdit = false;
  final edited = <String>[];

  @override
  Future<ChatMessage> editText(int chatId, int messageId, String text) async {
    if (failEdit) throw StateError('no');
    edited.add(text);
    return message(messageId, chatId: chatId, outgoing: true, text: text);
  }

  @override
  Future<List<ChatMessage>> search(
    int chatId,
    String query, {
    int limit = 50,
  }) async => [
    for (final m in pages)
      if (m.text.contains(query)) m,
  ];

  @override
  Future<void> markRead(int chatId, List<int> ids) async => read.addAll(ids);

  @override
  Future<void> deleteOwn(int chatId, List<int> ids) async =>
      deleted.addAll(ids);

  final muteCalls = <(int, Duration?)>[];
  final pinCalls = <(int, bool)>[];
  var failAction = false;

  @override
  Future<void> setMuted(int chatId, Duration? muteFor) async {
    if (failAction) throw StateError('no');
    muteCalls.add((chatId, muteFor));
  }

  @override
  Future<void> setPinned(int chatId, bool pinned) async {
    if (failAction) throw StateError('no');
    pinCalls.add((chatId, pinned));
  }

  final scheduledBy = <int, List<ScheduledMessage>>{};
  var failSchedule = false;

  @override
  Future<ScheduledMessage> scheduleText(
    int chatId,
    String text,
    DateTime sendAt, {
    int? replyTo,
  }) async {
    if (failSchedule) throw StateError('no');
    final m = ScheduledMessage(
      id: nextId++,
      chatId: chatId,
      kind: MessageKind.text,
      text: text,
      sendAt: sendAt,
    );
    scheduledBy.putIfAbsent(chatId, () => []).add(m);
    return m;
  }

  @override
  Future<List<ScheduledMessage>> scheduled(int chatId) async {
    if (failSchedule) throw StateError('no');
    return [...?scheduledBy[chatId]]
      ..sort((a, b) => a.sendAt.compareTo(b.sendAt));
  }

  @override
  Future<void> deleteScheduled(int chatId, List<int> ids) async {
    if (failSchedule) throw StateError('no');
    scheduledBy[chatId]?.removeWhere((m) => ids.contains(m.id));
  }

  @override
  Future<String?> localPath(int fileId, {bool wait = true}) async => null;

  @override
  Future<void> dispose() async => controller.close();
}
