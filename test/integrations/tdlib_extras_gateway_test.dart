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
}
