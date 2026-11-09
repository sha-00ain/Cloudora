import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/chat/chat_gateway.dart';
import '../../domain/chat/chat_models.dart';
import '../../domain/chat/schedule_rules.dart';

enum ConversationStatus { loading, ready, error }

enum ConversationNotice {
  sendFailed,
  deleteFailed,
  olderFailed,
  editFailed,
  scheduleFailed,
  scheduleTooSoon,
}

/// State of one open chat. Pure Dart: tested without widgets.
class ConversationController extends ChangeNotifier {
  ConversationController(this.gateway, this.chat, {this.pageSize = 40});

  final ChatGateway gateway;
  final ChatSummary chat;
  final int pageSize;

  ConversationStatus status = ConversationStatus.loading;

  /// Oldest first.
  final List<ChatMessage> messages = [];
  bool hasOlder = true;
  bool loadingOlder = false;
  ChatMessage? replyTo;
  ConversationNotice? notice;

  StreamSubscription<ChatEvent>? _sub;
  var _disposed = false;

  Future<void> start() async {
    _sub ??= gateway.events.listen(_onEvent);
    await gateway.open(chat.id);
    await _loadFirst();
  }

  Future<void> _loadFirst() async {
    status = ConversationStatus.loading;
    _changed();
    try {
      final page = await gateway.history(chat.id, limit: pageSize);
      messages
        ..clear()
        ..addAll(page.reversed);
      hasOlder = page.length >= pageSize;
      status = ConversationStatus.ready;
      await _markIncomingRead(page);
    } on Object {
      status = ConversationStatus.error;
    }
    _changed();
  }

  Future<void> retry() => _loadFirst();

  Future<void> loadOlder() async {
    if (loadingOlder || !hasOlder || messages.isEmpty) return;
    loadingOlder = true;
    _changed();
    try {
      final page = await gateway.history(
        chat.id,
        beforeMessageId: messages.first.id,
        limit: pageSize,
      );
      final known = messages.map((m) => m.id).toSet();
      final fresh = page.where((m) => !known.contains(m.id)).toList();
      messages.insertAll(0, fresh.reversed);
      hasOlder = fresh.length >= pageSize ~/ 2;
    } on Object {
      notice = ConversationNotice.olderFailed;
    }
    loadingOlder = false;
    _changed();
  }

  Future<void> _markIncomingRead(List<ChatMessage> page) async {
    final ids = [
      for (final m in page)
        if (!m.outgoing) m.id,
    ];
    if (ids.isNotEmpty) await gateway.markRead(chat.id, ids);
  }

  // ----------------------------------------------------------------- sending

  void setReply(ChatMessage? m) {
    replyTo = m;
    _changed();
  }

  Future<void> sendText(String text) async {
    final t = text.trim();
    if (t.isEmpty || !chat.canSend) return;
    final reply = replyTo?.id;
    replyTo = null;
    try {
      final m = await gateway.sendText(chat.id, t, replyTo: reply);
      _insert(m);
    } on Object {
      notice = ConversationNotice.sendFailed;
    }
    _changed();
  }

  Future<void> sendFiles(List<String> paths) async {
    if (!chat.canSend) return;
    final reply = replyTo?.id;
    replyTo = null;
    for (final path in paths) {
      try {
        _insert(await gateway.sendFile(chat.id, path, replyTo: reply));
      } on Object {
        notice = ConversationNotice.sendFailed;
      }
    }
    _changed();
  }

  // --------------------------------------------------------------- scheduled

  /// Messages waiting to be sent, soonest first. Filled by [loadScheduled].
  List<ScheduledMessage> scheduledMessages = const [];
  var scheduledLoading = false;
  var scheduledFailed = false;

  /// Schedules [text] for [at]. Returns true when Telegram accepted it.
  Future<bool> schedule(String text, DateTime at, {DateTime? now}) async {
    final t = text.trim();
    if (t.isEmpty || !chat.canSend) return false;
    if (!ScheduleRules.isValid(at, now ?? DateTime.now())) {
      notice = ConversationNotice.scheduleTooSoon;
      _changed();
      return false;
    }
    final reply = replyTo?.id;
    try {
      final m = await gateway.scheduleText(chat.id, t, at, replyTo: reply);
      replyTo = null;
      scheduledMessages = [...scheduledMessages, m]
        ..sort((a, b) => a.sendAt.compareTo(b.sendAt));
      _changed();
      return true;
    } on Object {
      notice = ConversationNotice.scheduleFailed;
      _changed();
      return false;
    }
  }

  Future<void> loadScheduled() async {
    scheduledLoading = true;
    scheduledFailed = false;
    _changed();
    try {
      scheduledMessages = await gateway.scheduled(chat.id);
    } on Object {
      scheduledFailed = true;
    }
    scheduledLoading = false;
    _changed();
  }

  Future<void> deleteScheduled(ScheduledMessage m) async {
    try {
      await gateway.deleteScheduled(chat.id, [m.id]);
      scheduledMessages = [
        for (final x in scheduledMessages)
          if (x.id != m.id) x,
      ];
    } on Object {
      notice = ConversationNotice.deleteFailed;
    }
    _changed();
  }

  /// Deletes a message the user sent, for everyone. Others' messages cannot be
  /// deleted from here.
  Future<void> deleteOwn(ChatMessage m) async {
    if (!m.outgoing) return;
    try {
      await gateway.deleteOwn(chat.id, [m.id]);
      messages.removeWhere((x) => x.id == m.id);
    } on Object {
      notice = ConversationNotice.deleteFailed;
    }
    _changed();
  }

  /// Changes the text of one of the user's own text messages.
  Future<void> editText(ChatMessage m, String text) async {
    final clean = text.trim();
    if (!m.outgoing || m.kind != MessageKind.text || clean.isEmpty) return;
    if (clean == m.text) return;
    try {
      final updated = await gateway.editText(chat.id, m.id, clean);
      final i = messages.indexWhere((x) => x.id == m.id);
      if (i >= 0) messages[i] = updated;
    } on Object {
      notice = ConversationNotice.editFailed;
    }
    _changed();
  }

  ConversationNotice? takeNotice() {
    final n = notice;
    notice = null;
    return n;
  }

  /// The message a reply points to, if it is loaded.
  ChatMessage? byId(int? id) {
    if (id == null) return null;
    for (final m in messages) {
      if (m.id == id) return m;
    }
    return null;
  }

  // ------------------------------------------------------------------ events

  void _insert(ChatMessage m) {
    if (messages.any((x) => x.id == m.id)) return;
    var i = messages.length;
    while (i > 0 && _after(messages[i - 1], m)) {
      i--;
    }
    messages.insert(i, m);
  }

  /// Whether [a] sorts after [b].
  bool _after(ChatMessage a, ChatMessage b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c > 0 : a.id > b.id;
  }

  void _onEvent(ChatEvent e) {
    switch (e) {
      case MessageAdded(:final message) when message.chatId == chat.id:
        _insert(message);
        if (!message.outgoing) {
          unawaited(gateway.markRead(chat.id, [message.id]));
        }
        _changed();
      case MessageChanged(:final message) when message.chatId == chat.id:
        final i = messages.indexWhere((x) => x.id == message.id);
        if (i >= 0) {
          messages[i] = message;
          _changed();
        }
      case MessagesDeleted(:final chatId, :final ids) when chatId == chat.id:
        messages.removeWhere((x) => ids.contains(x.id));
        _changed();
      case MessageSettled(:final oldId, :final message)
          when message.chatId == chat.id:
        final i = messages.indexWhere((x) => x.id == oldId);
        if (i >= 0) {
          messages[i] = message;
        } else {
          _insert(message);
        }
        _changed();
      default:
        break;
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_sub?.cancel());
    unawaited(gateway.close(chat.id));
    super.dispose();
  }
}
