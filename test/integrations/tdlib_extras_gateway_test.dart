import 'dart:async';

import 'package:cloudora/domain/chat/telegram_extras.dart';
import 'package:cloudora/integrations/telegram/td_transport.dart';
import 'package:cloudora/integrations/telegram/tdlib_extras_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<Map<String, dynamic>> sent;
  late StreamController<Map<String, dynamic>> updates;
  late TdlibExtrasGateway gateway;
  late Map<String, Map<String, dynamic> Function(Map<String, dynamic>)>
  handlers;

  setUp(() {
    sent = [];
    handlers = {};
    updates = StreamController<Map<String, dynamic>>.broadcast(sync: true);
    gateway = TdlibExtrasGateway(
      request: (r, {timeout = const Duration(seconds: 30)}) async {
        sent.add(r);
        final h = handlers[r['@type']];
        if (h != null) return h(r);
        return {'@type': 'ok'};
      },
    )..attach(updates.stream);
  });

  tearDown(() => updates.close());

  Map<String, dynamic> last(String type) =>
      sent.lastWhere((r) => r['@type'] == type);

  test(
    'quick replies come from updates and messages are loaded on demand',
    () async {
      handlers['loadQuickReplyShortcuts'] = (_) {
        updates.add({
          '@type': 'updateQuickReplyShortcut',
          'shortcut': {
            'id': 3,
            'name': 'hello',
            'message_count': 2,
            'first_message': {
              'content': {
                '@type': 'messageText',
                'text': {'text': 'Hi there'},
              },
            },
          },
        });
        updates.add({
          '@type': 'updateQuickReplyShortcuts',
          'shortcut_ids': [3],
        });
        return {};
      };
      handlers['loadQuickReplyShortcutMessages'] = (r) {
        updates.add({
          '@type': 'updateQuickReplyShortcutMessages',
          'shortcut_id': r['shortcut_id'],
          'messages': [
            {
              'id': 11,
              'content': {
                '@type': 'messageText',
                'text': {'text': 'Hi there'},
              },
            },
          ],
        });
        return {};
      };
      final list = await gateway.quickReplies();
      expect(list.single.name, 'hello');
      expect(list.single.count, 2);
      expect(list.single.firstText, 'Hi there');
      final items = await gateway.quickReplyMessages(3);
      expect(items.single.text, 'Hi there');
      expect(items.single.id, 11);
    },
  );

  test(
    'creating a quick reply checks the name and adds the first message',
    () async {
      await gateway.createQuickReply('faq', 'Answer');
      expect(
        sent.map((r) => r['@type']),
        containsAllInOrder([
          'checkQuickReplyShortcutName',
          'addQuickReplyShortcutMessage',
        ]),
      );
      final add = last('addQuickReplyShortcutMessage');
      expect(add['shortcut_name'], 'faq');
      expect(
        (add['input_message_content'] as Map)['text'],
        containsPair('text', 'Answer'),
      );
    },
  );

  test('sendQuickReply targets the chat and shortcut', () async {
    await gateway.sendQuickReply(55, 3);
    final r = last('sendQuickReplyShortcutMessages');
    expect(r['chat_id'], 55);
    expect(r['shortcut_id'], 3);
  });

  test('Telegram refusals become ExtrasException with its message', () async {
    handlers['sendQuickReplyShortcutMessages'] = (_) =>
        throw const TdError(400, 'PREMIUM_ACCOUNT_REQUIRED');
    expect(
      gateway.sendQuickReply(1, 1),
      throwsA(
        isA<ExtrasException>().having(
          (e) => e.message,
          'message',
          'PREMIUM_ACCOUNT_REQUIRED',
        ),
      ),
    );
  });

  test('boost status is parsed', () async {
    handlers['getChatBoostStatus'] = (_) => {
      'level': 2,
      'boost_count': 7,
      'current_level_boost_count': 5,
      'next_level_boost_count': 10,
      'boost_url': 'https://t.me/x?boost',
      'premium_member_count': 4,
      'premium_member_percentage': 12.5,
      'applied_slot_ids': [1],
    };
    final s = await gateway.boostStatus(9);
    expect(s.level, 2);
    expect(s.boosts, 7);
    expect(s.nextLevelBoosts, 10);
    expect(s.link, 'https://t.me/x?boost');
    expect(s.myBoostSlots, [1]);
    expect(last('getChatBoostStatus')['chat_id'], 9);
  });

  test('saved topics are gathered from updates, pinned first', () async {
    handlers['loadSavedMessagesTopics'] = (_) {
      for (final (id, pinned, date) in [(1, false, 200), (2, true, 100)]) {
        updates.add({
          '@type': 'updateSavedMessagesTopic',
          'topic': {
            'id': id,
            'is_pinned': pinned,
            'type': {'@type': 'savedMessagesTopicTypeMyNotes'},
            'last_message': {
              'date': date,
              'content': {
                '@type': 'messageText',
                'text': {'text': 't$id'},
              },
            },
          },
        });
      }
      return {};
    };
    final topics = await gateway.savedTopics();
    expect(topics.map((t) => t.id), [2, 1]);
    expect(topics.first.kind, SavedTopicKind.myNotes);
  });

  test('stars overview reads the balance and transactions', () async {
    handlers['getMe'] = (_) => {'id': 42};
    handlers['getStarTransactions'] = (_) => {
      'star_amount': {'star_count': 150},
      'transactions': [
        {
          'id': 'a',
          'star_amount': {'star_count': -25},
          'date': 1000,
          'is_refund': false,
          'type': {'@type': 'starTransactionTypeGiftPurchase'},
        },
      ],
    };
    final o = await gateway.stars();
    expect(o.balance, 150);
    expect(o.transactions.single.stars, -25);
    expect((last('getStarTransactions')['owner_id'] as Map)['user_id'], 42);
  });

  test('sendGift pays for the gift to the user', () async {
    await gateway.sendGift(77, 5, text: 'hi', private: true);
    final r = last('sendGift');
    expect(r['gift_id'], 77);
    expect((r['owner_id'] as Map)['user_id'], 5);
    expect(r['is_private'], isTrue);
  });

  test(
    'away message payload uses the shortcut, audience and schedule',
    () async {
      await gateway.setBusinessAway(
        const BusinessAutoReply(
          shortcutId: 4,
          audience: BusinessAudience.contacts,
          schedule: AwaySchedule.outsideHours,
          offlineOnly: true,
        ),
      );
      final r =
          last('setBusinessAwayMessageSettings')['away_message_settings']
              as Map;
      expect(r['shortcut_id'], 4);
      expect(r['offline_only'], isTrue);
      expect(
        (r['schedule'] as Map)['@type'],
        'businessAwayMessageScheduleOutsideOfOpeningHours',
      );
      final rec = r['recipients'] as Map;
      expect(rec['select_contacts'], isTrue);
      expect(rec['select_non_contacts'], isFalse);
    },
  );

  test('turning greeting off sends null', () async {
    await gateway.setBusinessGreeting(null);
    expect(
      last('setBusinessGreetingMessageSettings')['greeting_message_settings'],
      isNull,
    );
  });

  test('opening hours are sent as week minutes', () async {
    await gateway.setBusinessHours('Asia/Dhaka', const [
      OpenInterval(540, 1020),
    ]);
    final h = last('setBusinessOpeningHours')['opening_hours'] as Map;
    expect(h['time_zone_id'], 'Asia/Dhaka');
    expect(
      (h['opening_hours'] as List).single,
      containsPair('start_minute', 540),
    );
  });

  test('RTMP url and key', () async {
    handlers['getVideoChatRtmpUrl'] = (_) => {
      'url': 'rtmps://x/s/',
      'stream_key': 'k1',
    };
    handlers['replaceVideoChatRtmpUrl'] = (_) => {
      'url': 'rtmps://x/s/',
      'stream_key': 'k2',
    };
    expect((await gateway.rtmpInfo(1)).key, 'k1');
    expect((await gateway.replaceRtmpKey(1)).key, 'k2');
  });

  test(
    'upgradeGift passes 0 stars when the sender prepaid, else the price',
    () async {
      await gateway.upgradeGift(
        ReceivedGiftInfo(
          id: 'g1',
          from: '',
          text: '',
          stars: 10,
          date: DateTime(2026),
          upgraded: false,
          canUpgrade: true,
          upgradeStars: 50,
        ),
      );
      expect(last('upgradeGift')['star_count'], 50);
      await gateway.upgradeGift(
        ReceivedGiftInfo(
          id: 'g2',
          from: '',
          text: '',
          stars: 10,
          date: DateTime(2026),
          upgraded: false,
          canUpgrade: true,
          upgradeStars: 50,
          upgradePrepaid: true,
        ),
      );
      expect(last('upgradeGift')['star_count'], 0);
      expect(last('upgradeGift')['received_gift_id'], 'g2');
    },
  );

  test('prepaid giveaways are read and launched with parameters', () async {
    handlers['getChatBoostStatus'] = (_) => {
      'level': 1,
      'prepaid_giveaways': [
        {
          'id': 9,
          'winner_count': 5,
          'boost_count': 10,
          'prize': {'@type': 'giveawayPrizePremium', 'month_count': 3},
        },
      ],
    };
    final status = await gateway.boostStatus(4);
    final g = status.prepaid.single;
    expect((g.id, g.winners, g.months), (9, 5, 3));
    await gateway.launchGiveaway(
      4,
      g,
      winnersDate: DateTime.fromMillisecondsSinceEpoch(5000000),
      onlyNewMembers: true,
    );
    final r = last('launchPrepaidGiveaway');
    expect(r['giveaway_id'], 9);
    expect(r['winner_count'], 5);
    final p = r['parameters'] as Map;
    expect(p['boosted_chat_id'], 4);
    expect(p['only_new_members'], isTrue);
    expect(p['winners_selection_date'], 5000);
  });

  test('business intro and chatbot payloads', () async {
    await gateway.setBusinessIntro(
      const BusinessIntro(title: ' Hi ', message: 'Welcome'),
    );
    final s = last('setBusinessStartPage')['start_page'] as Map;
    expect(s['title'], 'Hi');
    expect(s['message'], 'Welcome');
    await gateway.setBusinessIntro(null);
    expect(last('setBusinessStartPage')['start_page'], isNull);

    handlers['searchPublicChat'] = (_) => {
      'type': {'@type': 'chatTypePrivate', 'user_id': 99},
    };
    await gateway.setBusinessBot(
      username: '@helper_bot',
      audience: BusinessAudience.newChats,
      canReply: true,
      canRead: false,
    );
    expect(last('searchPublicChat')['username'], 'helper_bot');
    final b = last('setBusinessConnectedBot')['bot'] as Map;
    expect(b['bot_user_id'], 99);
    expect((b['rights'] as Map)['can_reply'], isTrue);
    expect((b['rights'] as Map)['can_read_messages'], isFalse);
    expect((b['recipients'] as Map)['select_new_chats'], isTrue);
    expect((b['recipients'] as Map)['select_existing_chats'], isFalse);
    await gateway.removeBusinessBot(99);
    expect(last('deleteBusinessConnectedBot')['bot_user_id'], 99);
  });

  test('a bot can be limited to chosen chats', () async {
    handlers['searchPublicChat'] = (_) => {
      'type': {'@type': 'chatTypePrivate', 'user_id': 99},
    };
    await gateway.setBusinessBot(
      username: 'helper_bot',
      audience: BusinessAudience.chosen,
      canReply: true,
      canRead: true,
      chatIds: [11, 22],
    );
    final r =
        (last('setBusinessConnectedBot')['bot'] as Map)['recipients'] as Map;
    expect(r['chat_ids'], [11, 22]);
    expect(r['select_existing_chats'], isFalse);
    expect(r['select_new_chats'], isFalse);
    expect(r['select_contacts'], isFalse);
  });

  test('a public chat that is not a bot is refused', () async {
    handlers['searchPublicChat'] = (_) => {
      'type': {'@type': 'chatTypeSupergroup', 'supergroup_id': 1},
    };
    await expectLater(
      gateway.setBusinessBot(
        username: 'group',
        audience: BusinessAudience.everyone,
        canReply: true,
        canRead: true,
      ),
      throwsA(isA<ExtrasException>()),
    );
  });

  test(
    'buying Stars and creating a giveaway return the provider page',
    () async {
      handlers['getStarPaymentOptions'] = (_) => {
        'options': [
          {'star_count': 500, 'currency': 'USD', 'amount': 999},
        ],
      };
      handlers['getPaymentForm'] = (_) => {
        'type': {
          '@type': 'paymentFormTypeRegular',
          'payment_provider': {
            '@type': 'paymentProviderOther',
            'url': 'https://pay.example/x',
          },
        },
      };
      final o = (await gateway.starOptions()).single;
      expect((o.stars, o.amount), (500, 999));
      expect(await gateway.buyStarsUrl(o), 'https://pay.example/x');
      final purpose =
          (last('getPaymentForm')['input_invoice'] as Map)['purpose'] as Map;
      expect(purpose['@type'], 'telegramPaymentPurposeStars');
      expect(purpose['star_count'], 500);

      final option = GiveawayOption(
        premium: true,
        currency: 'USD',
        amount: 2000,
        months: 3,
        stars: 0,
        winnerChoices: const [5],
      );
      await gateway.createGiveawayUrl(
        4,
        option,
        5,
        winnersDate: DateTime.fromMillisecondsSinceEpoch(9000000),
      );
      final p2 =
          (last('getPaymentForm')['input_invoice'] as Map)['purpose'] as Map;
      expect(p2['@type'], 'telegramPaymentPurposePremiumGiveaway');
      expect(p2['month_count'], 3);
      expect((p2['parameters'] as Map)['boosted_chat_id'], 4);
    },
  );

  test('an unsupported payment provider is reported, not guessed', () async {
    handlers['getPaymentForm'] = (_) => {
      'type': {
        '@type': 'paymentFormTypeRegular',
        'payment_provider': {'@type': 'paymentProviderStripe'},
      },
    };
    await expectLater(
      gateway.buyStarsUrl(
        const StarOption(stars: 1, currency: 'USD', amount: 1),
      ),
      throwsA(isA<ExtrasException>()),
    );
  });

  test(
    'gift transfer resolves the username; resale price 0 clears it',
    () async {
      handlers['searchPublicChat'] = (_) => {
        'type': {'@type': 'chatTypePrivate', 'user_id': 77},
      };
      final g = ReceivedGiftInfo(
        id: 'u1',
        from: '',
        text: '',
        stars: 0,
        date: DateTime(2026),
        upgraded: true,
        canTransfer: true,
        transferStars: 25,
      );
      await gateway.transferGift(g, '@friend');
      final t = last('transferGift');
      expect((t['new_owner_id'] as Map)['user_id'], 77);
      expect(t['star_count'], 25);
      await gateway.setGiftPrice(g, 100);
      expect((last('setGiftResalePrice')['price'] as Map)['star_count'], 100);
      await gateway.setGiftPrice(g, 0);
      expect(last('setGiftResalePrice')['price'], isNull);
    },
  );
}
