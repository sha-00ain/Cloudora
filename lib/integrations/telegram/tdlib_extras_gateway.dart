import '../../domain/chat/telegram_extras.dart';
import 'td_transport.dart';
import 'tdlib_chat_mapper.dart';

/// [TelegramExtrasGateway] over TDLib 1.8.69 (quick replies, saved messages
/// topics, boosts, Stars, gifts, Business, RTMP keys).
class TdlibExtrasGateway implements TelegramExtrasGateway {
  TdlibExtrasGateway({required TdLongRequest request}) : _request = request;

  final TdLongRequest _request;

  Future<Map<String, dynamic>> _call(Map<String, dynamic> r) async {
    try {
      return await _request(r);
    } on TdError catch (e) {
      throw ExtrasException(e.message);
    }
  }

  static int _i(Object? v) => v is num ? v.toInt() : 0;
  static String _s(Object? v) => v is String ? v : '';
  static DateTime _d(Object? v) =>
      DateTime.fromMillisecondsSinceEpoch(_i(v) * 1000);
  static Map<String, dynamic> _m(Object? v) =>
      v is Map<String, dynamic> ? v : const {};
  static List<Map<String, dynamic>> _l(Object? v) =>
      v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];

  static String _contentText(Object? content) {
    final c = mapContent(content);
    if (c.text.isNotEmpty) return c.text;
    final type = _s(_m(content)['@type']);
    return type.isEmpty
        ? ''
        : '[${type.replaceFirst('message', '').toLowerCase()}]';
  }

  // ------------------------------------------------------------ quick replies

  final _shortcuts = <int, QuickReply>{};
  final _order = <int>[];
  final _byName = <String, int>{};

  /// Quick replies, their messages and Saved Messages topics arrive as
  /// updates; this keeps the latest of each. Call once with `tdUpdates`.
  void attach(Stream<Map<String, dynamic>> updates) {
    updates.listen((u) {
      switch (u['@type']) {
        case 'updateQuickReplyShortcutMessages':
          _qrMessages[_i(u['shortcut_id'])] = _l(u['messages']);
        case 'updateSavedMessagesTopic':
          final t = _topic(_m(u['topic']));
          if (t != null) _topics[t.id] = t;
        case 'updateQuickReplyShortcut':
          _store(_m(u['shortcut']));
        case 'updateQuickReplyShortcuts':
          _order
            ..clear()
            ..addAll(
              (u['shortcut_ids'] is List ? u['shortcut_ids'] as List : const [])
                  .map(_i),
            );
        case 'updateQuickReplyShortcutDeleted':
          final id = _i(u['shortcut_id']);
          _shortcuts.remove(id);
          _order.remove(id);
      }
    });
  }

  void _store(Map<String, dynamic> s) {
    final id = _i(s['id']);
    if (id == 0) return;
    final q = QuickReply(
      id: id,
      name: _s(s['name']),
      count: _i(s['message_count']),
      firstText: _contentText(_m(s['first_message'])['content']),
    );
    _shortcuts[id] = q;
    _byName[q.name] = id;
  }

  @override
  Future<List<QuickReply>> quickReplies() async {
    await _call(<String, dynamic>{'@type': 'loadQuickReplyShortcuts'});
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final list = [
      for (final id in _order)
        if (_shortcuts[id] case final q?) q,
    ];
    return list.isEmpty && _order.isEmpty ? _shortcuts.values.toList() : list;
  }

  @override
  Future<List<QuickReplyItem>> quickReplyMessages(int shortcutId) async {
    _qrMessages.remove(shortcutId);
    await _call(<String, dynamic>{
      '@type': 'loadQuickReplyShortcutMessages',
      'shortcut_id': shortcutId,
    });
    final messages = await _messagesOf(shortcutId);
    return [
      for (final m in messages)
        QuickReplyItem(id: _i(m['id']), text: _contentText(m['content'])),
    ];
  }

  final _qrMessages = <int, List<Map<String, dynamic>>>{};

  Future<List<Map<String, dynamic>>> _messagesOf(int shortcutId) async {
    // The messages arrive as an update after the load request.
    for (var i = 0; i < 20; i++) {
      final cached = _qrMessages[shortcutId];
      if (cached != null) return cached;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return _qrMessages[shortcutId] ?? const [];
  }

  Map<String, dynamic> _text(String text) => <String, dynamic>{
    '@type': 'inputMessageText',
    'text': <String, dynamic>{
      '@type': 'formattedText',
      'text': text,
      'entities': <Object>[],
    },
  };

  @override
  Future<void> createQuickReply(String name, String firstText) async {
    await _call(<String, dynamic>{
      '@type': 'checkQuickReplyShortcutName',
      'name': name,
    });
    await addQuickReplyText(name, firstText);
  }

  @override
  Future<void> addQuickReplyText(String shortcutName, String text) async {
    await _call(<String, dynamic>{
      '@type': 'addQuickReplyShortcutMessage',
      'shortcut_name': shortcutName,
      'reply_to_message_id': 0,
      'input_message_content': _text(text),
    });
    _qrMessages.removeWhere((id, _) => _shortcuts[id]?.name == shortcutName);
  }

  @override
  Future<void> renameQuickReply(int shortcutId, String name) async {
    await _call(<String, dynamic>{
      '@type': 'checkQuickReplyShortcutName',
      'name': name,
    });
    await _call(<String, dynamic>{
      '@type': 'setQuickReplyShortcutName',
      'shortcut_id': shortcutId,
      'name': name,
    });
  }

  @override
  Future<void> deleteQuickReply(int shortcutId) async {
    await _call(<String, dynamic>{
      '@type': 'deleteQuickReplyShortcut',
      'shortcut_id': shortcutId,
    });
    _shortcuts.remove(shortcutId);
    _order.remove(shortcutId);
  }

  @override
  Future<void> deleteQuickReplyMessage(int shortcutId, int messageId) async {
    await _call(<String, dynamic>{
      '@type': 'deleteQuickReplyShortcutMessages',
      'shortcut_id': shortcutId,
      'message_ids': <int>[messageId],
    });
    _qrMessages.remove(shortcutId);
  }

  @override
  Future<void> sendQuickReply(int chatId, int shortcutId) async {
    await _call(<String, dynamic>{
      '@type': 'sendQuickReplyShortcutMessages',
      'chat_id': chatId,
      'shortcut_id': shortcutId,
      'sending_id': 0,
    });
  }

  // --------------------------------------------------------- saved messages

  SavedTopic? _topic(Map<String, dynamic> t) {
    final id = _i(t['id']);
    if (id == 0) return null;
    final type = _m(t['type']);
    final kind = switch (type['@type']) {
      'savedMessagesTopicTypeMyNotes' => SavedTopicKind.myNotes,
      'savedMessagesTopicTypeAuthorHidden' => SavedTopicKind.hidden,
      _ => SavedTopicKind.fromChat,
    };
    final last = _m(t['last_message']);
    return SavedTopic(
      id: id,
      kind: kind,
      title: '',
      pinned: t['is_pinned'] == true,
      lastText: _contentText(last['content']),
      date: _d(last['date']),
      chatId: _i(type['chat_id']),
    );
  }

  final _topics = <int, SavedTopic>{};

  Future<String> _chatTitle(int chatId) async {
    if (chatId == 0) return '';
    try {
      final c = await _call(<String, dynamic>{
        '@type': 'getChat',
        'chat_id': chatId,
      });
      return _s(c['title']);
    } on Object {
      return '';
    }
  }

  @override
  Future<List<SavedTopic>> savedTopics() async {
    await _call(<String, dynamic>{
      '@type': 'loadSavedMessagesTopics',
      'limit': 100,
    });
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final list = _topics.values.toList()
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return b.date.compareTo(a.date);
      });
    final out = <SavedTopic>[];
    for (final t in list) {
      out.add(
        SavedTopic(
          id: t.id,
          kind: t.kind,
          title: await _chatTitle(t.chatId),
          pinned: t.pinned,
          lastText: t.lastText,
          date: t.date,
          chatId: t.chatId,
        ),
      );
    }
    return out;
  }

  @override
  Future<List<SavedTopicMessage>> savedTopicHistory(
    int topicId, {
    int fromMessageId = 0,
  }) async {
    final r = await _call(<String, dynamic>{
      '@type': 'getSavedMessagesTopicHistory',
      'saved_messages_topic_id': topicId,
      'from_message_id': fromMessageId,
      'offset': 0,
      'limit': 50,
    });
    return [
      for (final m in _l(r['messages']))
        SavedTopicMessage(
          id: _i(m['id']),
          text: _contentText(m['content']),
          date: _d(m['date']),
        ),
    ];
  }

  @override
  Future<void> pinSavedTopic(int topicId, bool pinned) async {
    await _call(<String, dynamic>{
      '@type': 'toggleSavedMessagesTopicIsPinned',
      'saved_messages_topic_id': topicId,
      'is_pinned': pinned,
    });
    final t = _topics[topicId];
    if (t != null) {
      _topics[topicId] = SavedTopic(
        id: t.id,
        kind: t.kind,
        title: t.title,
        pinned: pinned,
        lastText: t.lastText,
        date: t.date,
        chatId: t.chatId,
      );
    }
  }

  @override
  Future<void> deleteSavedTopic(int topicId) async {
    await _call(<String, dynamic>{
      '@type': 'deleteSavedMessagesTopicHistory',
      'saved_messages_topic_id': topicId,
    });
    _topics.remove(topicId);
  }

  // ----------------------------------------------------------------- boosts

  @override
  Future<BoostStatus> boostStatus(int chatId) async {
    final r = await _call(<String, dynamic>{
      '@type': 'getChatBoostStatus',
      'chat_id': chatId,
    });
    return BoostStatus(
      level: _i(r['level']),
      boosts: _i(r['boost_count']),
      currentLevelBoosts: _i(r['current_level_boost_count']),
      nextLevelBoosts: _i(r['next_level_boost_count']),
      link: _s(r['boost_url']),
      premiumMembers: _i(r['premium_member_count']),
      premiumPercent: (r['premium_member_percentage'] as num?)?.toDouble() ?? 0,
      myBoostSlots:
          (r['applied_slot_ids'] is List
                  ? r['applied_slot_ids'] as List
                  : const [])
              .map(_i)
              .toList(),
    );
  }

  @override
  Future<List<BoostSlot>> boostSlots() async {
    final r = await _call(<String, dynamic>{
      '@type': 'getAvailableChatBoostSlots',
    });
    return [
      for (final s in _l(r['slots']))
        BoostSlot(
          id: _i(s['slot_id']),
          boostedChatId: _i(s['currently_boosted_chat_id']),
          expires: _i(s['expiration_date']) == 0
              ? null
              : _d(s['expiration_date']),
          cooldownUntil: _i(s['cooldown_until_date']) == 0
              ? null
              : _d(s['cooldown_until_date']),
        ),
    ];
  }

  @override
  Future<void> boostChat(int chatId, List<int> slotIds) async {
    await _call(<String, dynamic>{
      '@type': 'boostChat',
      'chat_id': chatId,
      'slot_ids': slotIds,
    });
  }

  @override
  Future<List<Booster>> boosters(int chatId) async {
    final r = await _call(<String, dynamic>{
      '@type': 'getChatBoosts',
      'chat_id': chatId,
      'only_gift_codes': false,
      'offset': '',
      'limit': 50,
    });
    return [
      for (final b in _l(r['boosts']))
        Booster(
          name: await _boosterName(_m(b['source'])),
          count: _i(b['count']),
          expires: _i(b['expiration_date']) == 0
              ? null
              : _d(b['expiration_date']),
        ),
    ];
  }

  Future<String> _boosterName(Map<String, dynamic> source) async {
    final id = _i(source['user_id']);
    if (id == 0) return '';
    try {
      final u = await _call(<String, dynamic>{
        '@type': 'getUser',
        'user_id': id,
      });
      return '${_s(u['first_name'])} ${_s(u['last_name'])}'.trim();
    } on Object {
      return '';
    }
  }

  // -------------------------------------------------------- Stars and gifts

  Map<String, dynamic> get _me => <String, dynamic>{
    '@type': 'messageSenderUser',
    'user_id': _meId,
  };
  int _meId = 0;

  Future<void> _ensureMe() async {
    if (_meId != 0) return;
    _meId = _i((await _call(<String, dynamic>{'@type': 'getMe'}))['id']);
  }

  @override
  Future<StarsOverview> stars({String offset = ''}) async {
    await _ensureMe();
    final r = await _call(<String, dynamic>{
      '@type': 'getStarTransactions',
      'owner_id': _me,
      'subscription_id': '',
      'offset': offset,
      'limit': 50,
    });
    return StarsOverview(
      balance: _i(_m(r['star_amount'])['star_count']),
      nextOffset: _s(r['next_offset']),
      transactions: [
        for (final t in _l(r['transactions']))
          StarTransactionInfo(
            id: _s(t['id']),
            stars: _i(_m(t['star_amount'])['star_count']),
            date: _d(t['date']),
            refund: t['is_refund'] == true,
            kind: _s(
              _m(t['type'])['@type'],
            ).replaceFirst('starTransactionType', ''),
          ),
      ],
    );
  }

  @override
  Future<List<GiftOption>> gifts() async {
    final r = await _call(<String, dynamic>{'@type': 'getAvailableGifts'});
    return [
      for (final a in _l(r['gifts']))
        if (_m(a['gift']) case final g when _i(g['id']) != 0)
          GiftOption(
            id: _i(g['id']),
            stars: _i(g['star_count']),
            emoji: _s(_m(g['sticker'])['emoji']),
            limited: _i(_m(g['overall_limits'])['total_count']) > 0,
            soldOut:
                _i(_m(g['overall_limits'])['total_count']) > 0 &&
                _i(_m(g['overall_limits'])['remaining_count']) == 0,
          ),
    ];
  }

  @override
  Future<void> sendGift(
    int giftId,
    int userId, {
    String text = '',
    bool private = false,
  }) async {
    await _call(<String, dynamic>{
      '@type': 'sendGift',
      'gift_id': giftId,
      'owner_id': <String, dynamic>{
        '@type': 'messageSenderUser',
        'user_id': userId,
      },
      'text': <String, dynamic>{
        '@type': 'formattedText',
        'text': text,
        'entities': <Object>[],
      },
      'is_private': private,
      'pay_for_upgrade': false,
    });
  }

  @override
  Future<List<ReceivedGiftInfo>> receivedGifts() async {
    await _ensureMe();
    final r = await _call(<String, dynamic>{
      '@type': 'getReceivedGifts',
      'business_connection_id': '',
      'owner_id': _me,
      'collection_id': 0,
      'exclude_unsaved': false,
      'exclude_saved': false,
      'exclude_unlimited': false,
      'exclude_upgradable': false,
      'exclude_non_upgradable': false,
      'exclude_upgraded': false,
      'exclude_without_colors': false,
      'exclude_hosted': false,
      'sort_by_price': false,
      'offset': '',
      'limit': 50,
    });
    return [
      for (final g in _l(r['gifts']))
        ReceivedGiftInfo(
          id: _s(g['received_gift_id']),
          from: await _boosterName(_m(g['sender_id'])),
          text: _s(_m(g['text'])['text']),
          stars: _i(_m(_m(g['gift'])['gift'])['star_count']),
          date: _d(g['date']),
          upgraded: _m(g['gift'])['@type'] == 'sentGiftUpgraded',
        ),
    ];
  }

  // --------------------------------------------------------------- Business

  BusinessAudience _audience(Map<String, dynamic> r) {
    if (r['select_new_chats'] == true && r['select_existing_chats'] != true)
      return BusinessAudience.newChats;
    if (r['select_contacts'] == true && r['select_non_contacts'] != true)
      return BusinessAudience.contacts;
    if (r['select_non_contacts'] == true && r['select_contacts'] != true)
      return BusinessAudience.nonContacts;
    return BusinessAudience.everyone;
  }

  Map<String, dynamic> _recipients(BusinessAudience a) => <String, dynamic>{
    '@type': 'businessRecipients',
    'chat_ids': <int>[],
    'excluded_chat_ids': <int>[],
    'select_existing_chats': a == BusinessAudience.everyone,
    'select_new_chats':
        a == BusinessAudience.everyone || a == BusinessAudience.newChats,
    'select_contacts':
        a == BusinessAudience.everyone || a == BusinessAudience.contacts,
    'select_non_contacts':
        a == BusinessAudience.everyone || a == BusinessAudience.nonContacts,
    'exclude_selected': false,
  };

  @override
  Future<BusinessSettings> business() async {
    await _ensureMe();
    final full = await _call(<String, dynamic>{
      '@type': 'getUserFullInfo',
      'user_id': _meId,
    });
    final info = _m(full['business_info']);
    final hours = _m(info['opening_hours']);
    final greeting = _m(info['greeting_message_settings']);
    final away = _m(info['away_message_settings']);
    var links = <({String title, String link, int views})>[];
    try {
      final l = await _call(<String, dynamic>{'@type': 'getBusinessChatLinks'});
      links = [
        for (final c in _l(l['links']))
          (
            title: _s(c['title']),
            link: _s(c['link']),
            views: _i(c['view_count']),
          ),
      ];
    } on Object {
      // Not a Business account.
    }
    AwaySchedule schedule(Map<String, dynamic> s) => switch (s['@type']) {
      'businessAwayMessageScheduleOutsideOfOpeningHours' =>
        AwaySchedule.outsideHours,
      'businessAwayMessageScheduleCustom' => AwaySchedule.custom,
      _ => AwaySchedule.always,
    };
    final sched = _m(away['schedule']);
    return BusinessSettings(
      timeZoneId: _s(hours['time_zone_id']),
      hours: [
        for (final i in _l(hours['opening_hours']))
          OpenInterval(_i(i['start_minute']), _i(i['end_minute'])),
      ],
      address: _s(_m(info['location'])['address']),
      greeting: greeting.isEmpty
          ? null
          : BusinessAutoReply(
              shortcutId: _i(greeting['shortcut_id']),
              audience: _audience(_m(greeting['recipients'])),
              inactivityDays: _i(greeting['inactivity_days']) == 0
                  ? 7
                  : _i(greeting['inactivity_days']),
            ),
      away: away.isEmpty
          ? null
          : BusinessAutoReply(
              shortcutId: _i(away['shortcut_id']),
              audience: _audience(_m(away['recipients'])),
              schedule: schedule(sched),
              offlineOnly: away['offline_only'] == true,
              customStart: sched['start_date'] == null
                  ? null
                  : _d(sched['start_date']),
              customEnd: sched['end_date'] == null
                  ? null
                  : _d(sched['end_date']),
            ),
      chatLinks: links,
    );
  }

  @override
  Future<List<TimeZoneOption>> timeZones() async {
    final r = await _call(<String, dynamic>{'@type': 'getTimeZones'});
    return [
      for (final z in _l(r['time_zones']))
        TimeZoneOption(_s(z['id']), _s(z['name']), _i(z['utc_time_offset'])),
    ];
  }

  @override
  Future<void> setBusinessHours(
    String timeZoneId,
    List<OpenInterval> hours,
  ) async {
    await _call(<String, dynamic>{
      '@type': 'setBusinessOpeningHours',
      'opening_hours': hours.isEmpty
          ? null
          : <String, dynamic>{
              '@type': 'businessOpeningHours',
              'time_zone_id': timeZoneId,
              'opening_hours': [
                for (final h in hours)
                  <String, dynamic>{
                    '@type': 'businessOpeningHoursInterval',
                    'start_minute': h.start,
                    'end_minute': h.end,
                  },
              ],
            },
    });
  }

  @override
  Future<void> setBusinessAddress(String address) async {
    await _call(<String, dynamic>{
      '@type': 'setBusinessLocation',
      'location': address.trim().isEmpty
          ? null
          : <String, dynamic>{
              '@type': 'businessLocation',
              'location': null,
              'address': address.trim(),
            },
    });
  }

  @override
  Future<void> setBusinessGreeting(BusinessAutoReply? g) async {
    await _call(<String, dynamic>{
      '@type': 'setBusinessGreetingMessageSettings',
      'greeting_message_settings': g == null
          ? null
          : <String, dynamic>{
              '@type': 'businessGreetingMessageSettings',
              'shortcut_id': g.shortcutId,
              'recipients': _recipients(g.audience),
              'inactivity_days': g.inactivityDays,
            },
    });
  }

  @override
  Future<void> setBusinessAway(BusinessAutoReply? a) async {
    await _call(<String, dynamic>{
      '@type': 'setBusinessAwayMessageSettings',
      'away_message_settings': a == null
          ? null
          : <String, dynamic>{
              '@type': 'businessAwayMessageSettings',
              'shortcut_id': a.shortcutId,
              'recipients': _recipients(a.audience),
              'schedule': switch (a.schedule) {
                AwaySchedule.always => <String, dynamic>{
                  '@type': 'businessAwayMessageScheduleAlways',
                },
                AwaySchedule.outsideHours => <String, dynamic>{
                  '@type': 'businessAwayMessageScheduleOutsideOfOpeningHours',
                },
                AwaySchedule.custom => <String, dynamic>{
                  '@type': 'businessAwayMessageScheduleCustom',
                  'start_date':
                      (a.customStart ?? DateTime.now())
                          .millisecondsSinceEpoch ~/
                      1000,
                  'end_date':
                      (a.customEnd ??
                              DateTime.now().add(const Duration(days: 1)))
                          .millisecondsSinceEpoch ~/
                      1000,
                },
              },
              'offline_only': a.offlineOnly,
            },
    });
  }

  // ------------------------------------------------------------------- RTMP

  RtmpInfo _rtmp(Map<String, dynamic> r) =>
      RtmpInfo(url: _s(r['url']), key: _s(r['stream_key']));

  @override
  Future<RtmpInfo> rtmpInfo(int chatId) async => _rtmp(
    await _call(<String, dynamic>{
      '@type': 'getVideoChatRtmpUrl',
      'chat_id': chatId,
    }),
  );

  @override
  Future<RtmpInfo> replaceRtmpKey(int chatId) async => _rtmp(
    await _call(<String, dynamic>{
      '@type': 'replaceVideoChatRtmpUrl',
      'chat_id': chatId,
    }),
  );
}
