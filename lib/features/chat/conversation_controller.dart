import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/io/location_provider.dart';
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
  actionFailed,
  translateFailed,
  locationUnavailable,
}

/// State of one open chat. Pure Dart: tested without widgets.
class ConversationController extends ChangeNotifier {
  ConversationController(
    this.gateway,
    this.chat, {
    this.pageSize = 40,
    this.sendReadReceipts,
    this.noLinkPreview,
    this.keepDeleted,
    this.rewriteOutgoing,
    this.topicId = 0,
    this.autoTranslateTo,
  });

  /// Language to translate incoming messages into; null or empty: off.
  final String? Function()? autoTranslateTo;

  /// Automatic translations of incoming messages, by message id.
  final translations = <int, String>{};

  /// Numbers about the messages loaded so far.
  ({int total, int mine, int media, int words}) stats() {
    var mine = 0;
    var media = 0;
    var words = 0;
    for (final m in messages) {
      if (m.outgoing) mine++;
      if (m.attachment != null) media++;
      final t = m.text.trim();
      if (t.isNotEmpty) words += t.split(RegExp(r'\s+')).length;
    }
    return (total: messages.length, mine: mine, media: media, words: words);
  }

  Future<void> _autoTranslate(List<ChatMessage> page) async {
    final lang = autoTranslateTo?.call();
    if (lang == null || lang.isEmpty) return;
    for (final m in page) {
      if (m.outgoing ||
          m.text.trim().isEmpty ||
          translations.containsKey(m.id)) {
        continue;
      }
      try {
        final t = await gateway.translate(m.text, lang);
        if (t.trim().isNotEmpty && t.trim() != m.text.trim()) {
          translations[m.id] = t;
          _changed();
        }
      } on Object {
        return; // Translation is optional; stop on the first failure.
      }
    }
  }

  /// Root message id of the forum topic this view shows (0: the whole chat).
  final int topicId;

  /// Text replacer: rewrites outgoing text just before it is sent.
  final String Function(String)? rewriteOutgoing;

  /// Ghost mode asks here whether to tell others their messages were read.
  final bool Function()? sendReadReceipts;

  /// Whether new messages go out without a link preview.
  final bool Function()? noLinkPreview;

  /// When on, messages deleted by others stay in the list, marked as deleted.
  final bool Function()? keepDeleted;

  /// Ids of messages that were deleted while this chat was open and kept.
  final deletedIds = <int>{};

  bool get _mayRead => sendReadReceipts?.call() ?? true;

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
    unawaited(_loadBotCommands());
  }

  Future<void> _loadFirst() async {
    status = ConversationStatus.loading;
    _changed();
    try {
      final page = await gateway.history(
        chat.id,
        limit: pageSize,
        topicId: topicId,
      );
      messages
        ..clear()
        ..addAll(page.reversed);
      hasOlder = page.length >= pageSize;
      status = ConversationStatus.ready;
      await _markIncomingRead(page);
      unawaited(_autoTranslate(page.reversed.toList()));
    } on Object {
      status = ConversationStatus.error;
    }
    _changed();
  }

  /// Commands of the bot this chat is with (empty for everything else).
  List<BotCommand> botCommands = const [];

  Future<void> _loadBotCommands() async {
    if (chat.kind != ChatKind.person || chat.secret) return;
    try {
      botCommands = await gateway.botCommands(chat.id);
    } on Object {
      botCommands = const [];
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
        topicId: topicId,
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
    if (ids.isNotEmpty && _mayRead) await gateway.markRead(chat.id, ids);
  }

  // ----------------------------------------------------------------- sending

  void setReply(ChatMessage? m) {
    replyTo = m;
    _changed();
  }

  Future<void> sendText(String text) async {
    final t = (rewriteOutgoing?.call(text.trim()) ?? text.trim()).trim();
    if (t.isEmpty || !chat.canSend) return;
    final reply = replyTo?.id ?? (topicId != 0 ? topicId : null);
    replyTo = null;
    try {
      final m = await gateway.sendText(
        chat.id,
        t,
        replyTo: reply,
        noLinkPreview: noLinkPreview?.call() ?? false,
      );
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

  /// Deletes any messages of this chat (for everyone when [revoke]).
  Future<bool> deleteMessages(
    List<ChatMessage> items, {
    required bool revoke,
  }) async {
    if (items.isEmpty) return true;
    final ids = [for (final m in items) m.id];
    try {
      await gateway.deleteMessages(chat.id, ids, revoke: revoke);
      messages.removeWhere((x) => ids.contains(x.id));
      _changed();
      return true;
    } on Object {
      notice = ConversationNotice.deleteFailed;
      _changed();
      return false;
    }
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

  // ------------------------------------------------------------ Phase 24

  /// Adds the user's [emoji] to [m], or removes it when already chosen. The
  /// list is updated at once; Telegram's update confirms or corrects it.
  Future<void> toggleReaction(ChatMessage m, String emoji) async {
    final had = m.reactions.any((r) => r.emoji == emoji && r.mine);
    final i = messages.indexWhere((x) => x.id == m.id);
    final before = i >= 0 ? messages[i] : null;
    if (before != null) {
      messages[i] = before.withReactions(
        _applyReaction(before.reactions, emoji, add: !had),
      );
      _changed();
    }
    try {
      await gateway.react(chat.id, m.id, emoji, add: !had);
    } on Object {
      final j = messages.indexWhere((x) => x.id == m.id);
      if (before != null && j >= 0) messages[j] = before;
      notice = ConversationNotice.actionFailed;
      _changed();
    }
  }

  /// One reaction per user (Telegram's rule without Premium): choosing a new
  /// emoji replaces the old one.
  static List<MessageReaction> _applyReaction(
    List<MessageReaction> list,
    String emoji, {
    required bool add,
  }) {
    final out = <MessageReaction>[];
    var found = false;
    for (final r in list) {
      if (r.emoji == emoji) {
        found = true;
        if (add) {
          out.add(
            MessageReaction(emoji: emoji, count: r.count + 1, mine: true),
          );
        } else if (r.count > 1) {
          out.add(
            MessageReaction(emoji: emoji, count: r.count - 1, mine: false),
          );
        }
      } else if (add && r.mine) {
        if (r.count > 1) {
          out.add(
            MessageReaction(emoji: r.emoji, count: r.count - 1, mine: false),
          );
        }
      } else {
        out.add(r);
      }
    }
    if (add && !found) {
      out.add(MessageReaction(emoji: emoji, count: 1, mine: true));
    }
    out.sort((a, b) => b.count.compareTo(a.count));
    return out;
  }

  /// Pins or unpins [m] in the chat. Returns false when Telegram refused
  /// (for example without the right to pin).
  Future<bool> setPinned(ChatMessage m, bool pinned) async {
    try {
      await gateway.setMessagePinned(chat.id, m.id, pinned);
      final i = messages.indexWhere((x) => x.id == m.id);
      if (i >= 0) messages[i] = messages[i].withPinned(pinned);
      _changed();
      return true;
    } on Object {
      notice = ConversationNotice.actionFailed;
      _changed();
      return false;
    }
  }

  /// Forwards [m] to chat [toChatId].
  Future<bool> forward(
    ChatMessage m,
    int toChatId, {
    bool asCopy = false,
  }) async {
    try {
      await gateway.forward(chat.id, [m.id], toChatId, asCopy: asCopy);
      return true;
    } on Object {
      notice = ConversationNotice.actionFailed;
      _changed();
      return false;
    }
  }

  Future<bool> setAutoDelete(Duration? after) async {
    try {
      await gateway.setAutoDelete(chat.id, after);
      return true;
    } on Object {
      notice = ConversationNotice.actionFailed;
      _changed();
      return false;
    }
  }

  Future<bool> clearHistory({bool forEveryone = false}) async {
    try {
      await gateway.clearHistory(chat.id, forEveryone: forEveryone);
      messages.clear();
      hasOlder = false;
      _changed();
      return true;
    } on Object {
      notice = ConversationNotice.actionFailed;
      _changed();
      return false;
    }
  }

  // ---------------------------------------------------- Phase 26 / 29 extras

  /// Translates a message into [languageCode]. Returns null on failure.
  Future<String?> translate(ChatMessage m, String languageCode) async {
    if (m.text.trim().isEmpty) return null;
    try {
      return await gateway.translate(m.text, languageCode);
    } on Object {
      notice = ConversationNotice.translateFailed;
      _changed();
      return null;
    }
  }

  /// Copies a message to the user's "Saved Messages".
  Future<bool> saveToSaved(ChatMessage m) async {
    try {
      final saved = await gateway.savedMessagesId();
      if (saved == null) throw StateError('no saved chat');
      await gateway.forward(chat.id, [m.id], saved);
      return true;
    } on Object {
      notice = ConversationNotice.actionFailed;
      _changed();
      return false;
    }
  }

  /// Schedules [text] first at [first] and then again every day or week.
  /// Returns how many copies Telegram accepted (0 when none).
  Future<int> scheduleRepeating(
    String text,
    DateTime first,
    Repeat repeat,
    int count, {
    DateTime? now,
  }) async {
    final t = text.trim();
    if (t.isEmpty || !chat.canSend) return 0;
    final times = ScheduleRules.occurrences(
      first,
      repeat,
      count,
      now ?? DateTime.now(),
    );
    if (times.isEmpty) {
      notice = ConversationNotice.scheduleTooSoon;
      _changed();
      return 0;
    }
    var done = 0;
    for (final at in times) {
      try {
        final m = await gateway.scheduleText(chat.id, t, at);
        scheduledMessages = [...scheduledMessages, m];
        done++;
      } on Object {
        notice = ConversationNotice.scheduleFailed;
        break;
      }
    }
    scheduledMessages = [...scheduledMessages]
      ..sort((a, b) => a.sendAt.compareTo(b.sendAt));
    _changed();
    return done;
  }

  /// Sends a poll with 2-10 non-empty options.
  Future<bool> sendPoll(
    String question,
    List<String> options, {
    bool anonymous = true,
    bool multiple = false,
  }) async {
    final q = question.trim();
    final o = [
      for (final x in options)
        if (x.trim().isNotEmpty) x.trim(),
    ];
    if (q.isEmpty || o.length < 2 || o.length > 10 || !chat.canSend) {
      return false;
    }
    try {
      _insert(
        await gateway.sendPoll(
          chat.id,
          q,
          o,
          anonymous: anonymous,
          multiple: multiple,
        ),
      );
      _changed();
      return true;
    } on Object {
      notice = ConversationNotice.sendFailed;
      _changed();
      return false;
    }
  }

  // ------------------------------------------------------ live location

  StreamSubscription<GeoPoint>? _liveSub;
  Timer? _liveTimer;
  int? _liveMessageId;

  /// A live location of ours is running in this chat (only while Cloudora is open).
  bool get liveActive => _liveMessageId != null;

  /// Shares the current position once. False when the phone does not allow it.
  Future<bool> shareCurrentLocation(LocationProvider provider) async {
    final p = await provider.current();
    if (p == null) {
      notice = ConversationNotice.locationUnavailable;
      _changed();
      return false;
    }
    return sendLocation(p.lat, p.lng);
  }

  /// Starts a live location for [seconds]. Position updates are sent while the
  /// app stays open; Telegram stops showing it when the time is over.
  Future<bool> startLiveLocation(LocationProvider provider, int seconds) async {
    if (!chat.canSend || liveActive || seconds < 60 || seconds > 86400) {
      return false;
    }
    final p = await provider.current();
    if (p == null) {
      notice = ConversationNotice.locationUnavailable;
      _changed();
      return false;
    }
    try {
      final m = await gateway.sendLiveLocation(chat.id, p.lat, p.lng, seconds);
      _insert(m);
      _liveMessageId = m.id;
      // ignore: cancel_subscriptions
      _liveSub = provider.watch().listen((g) {
        final id = _liveMessageId;
        if (id != null) unawaited(_pushLive(id, g));
      });
      _liveTimer = Timer(
        Duration(seconds: seconds),
        () => unawaited(stopLiveLocation()),
      );
      _changed();
      return true;
    } on Object {
      notice = ConversationNotice.sendFailed;
      _changed();
      return false;
    }
  }

  Future<void> _pushLive(int id, GeoPoint g) async {
    try {
      await gateway.updateLiveLocation(chat.id, id, g.lat, g.lng);
    } on Object {
      // The next reading tries again.
    }
  }

  Future<void> stopLiveLocation() async {
    final id = _liveMessageId;
    _liveMessageId = null;
    _liveTimer?.cancel();
    _liveTimer = null;
    final sub = _liveSub;
    _liveSub = null;
    _changed(); // the button goes away at once, before Telegram answers
    if (sub != null) unawaited(sub.cancel());
    if (id != null) {
      try {
        await gateway.stopLiveLocation(chat.id, id);
      } on Object {
        // Telegram ends it when the time is up anyway.
      }
    }
    _changed();
  }

  Future<bool> _send(
    Future<ChatMessage> Function() body, {
    ConversationNotice? fail,
  }) async {
    if (!chat.canSend) return false;
    try {
      _insert(await body());
      _changed();
      return true;
    } on Object {
      notice = fail ?? ConversationNotice.sendFailed;
      _changed();
      return false;
    }
  }

  Future<bool> sendSticker(StickerItem s) =>
      _send(() => gateway.sendSticker(chat.id, s));

  Future<bool> sendGif(GifItem g) => _send(() => gateway.sendGif(chat.id, g));

  /// A photo that disappears: [seconds] 0 = once, else 1-60.
  Future<bool> sendDisappearing(String path, int seconds) {
    if (seconds < 0 ||
        seconds > 60 ||
        chat.kind != ChatKind.person ||
        chat.secret) {
      return Future.value(false);
    }
    return _send(() => gateway.sendDisappearingPhoto(chat.id, path, seconds));
  }

  /// Sends a recorded voice note and removes the temporary file.
  Future<bool> sendVoice(String path, int seconds) async {
    if (seconds < 1 || !chat.canSend) return false;
    try {
      _insert(await gateway.sendVoiceNote(chat.id, path, seconds));
      _changed();
      return true;
    } on Object {
      notice = ConversationNotice.sendFailed;
      _changed();
      return false;
    }
  }

  /// Sends a location pin; coordinates outside the globe are refused.
  Future<bool> sendLocation(double lat, double lng) async {
    if (!chat.canSend ||
        lat.isNaN ||
        lng.isNaN ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180) {
      return false;
    }
    try {
      _insert(await gateway.sendLocation(chat.id, lat, lng));
      _changed();
      return true;
    } on Object {
      notice = ConversationNotice.sendFailed;
      _changed();
      return false;
    }
  }

  /// Sends a contact card typed in by the user.
  Future<bool> sendContact(
    String phone,
    String firstName, {
    String lastName = '',
  }) async {
    final p = phone.trim();
    final f = firstName.trim();
    if (p.isEmpty || f.isEmpty || !chat.canSend) return false;
    try {
      _insert(
        await gateway.sendContact(
          chat.id,
          phone: p,
          firstName: f,
          lastName: lastName.trim(),
        ),
      );
      _changed();
      return true;
    } on Object {
      notice = ConversationNotice.sendFailed;
      _changed();
      return false;
    }
  }

  /// Saves the message box text as the chat's draft (empty removes it).
  /// Skipped when it equals what Telegram already has.
  Future<void> saveDraft(String text) async {
    if (!chat.canSend || text == chat.draft) return;
    try {
      await gateway.setDraft(chat.id, text);
    } on Object {
      // A draft is a convenience; losing it must never get in the way.
    }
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
        unawaited(_autoTranslate([message]));
        if (!message.outgoing && _mayRead) {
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
        if (keepDeleted?.call() ?? false) {
          for (final m in messages) {
            if (ids.contains(m.id)) deletedIds.add(m.id);
          }
        } else {
          messages.removeWhere((x) => ids.contains(x.id));
        }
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
    if (liveActive) unawaited(stopLiveLocation());
    _disposed = true;
    unawaited(_sub?.cancel());
    unawaited(gateway.close(chat.id));
    super.dispose();
  }
}
