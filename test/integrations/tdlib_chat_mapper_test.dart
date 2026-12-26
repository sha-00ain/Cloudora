import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/integrations/telegram/tdlib_chat_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> chat(Map<String, dynamic> type, {String order = '55'}) => {
  'id': 7,
  'title': 'Ann',
  'type': type,
  'unread_count': 3,
  'positions': [
    {
      'list': {'@type': 'chatListMain'},
      'order': order,
      'is_pinned': true,
    },
  ],
  'notification_settings': {'mute_for': 0},
  'last_message': {
    'date': 1700000000,
    'content': {
      'text': {'text': 'hello'},
      '@type': 'messageText',
    },
  },
};

void main() {
  group('mapChat', () {
    test('maps a private chat', () {
      final c = mapChat(
        chat({'@type': 'chatTypePrivate', 'user_id': 5}),
        meId: 1,
      )!;
      expect(c.kind, ChatKind.person);
      expect(c.order, 55);
      expect(c.pinned, isTrue);
      expect(c.unread, 3);
      expect(c.lastText, 'hello');
      expect(c.canSend, isTrue);
    });

    test('recognises Saved Messages', () {
      final c = mapChat(
        chat({'@type': 'chatTypePrivate', 'user_id': 1}),
        meId: 1,
      )!;
      expect(c.kind, ChatKind.savedMessages);
    });

    test('channels are read-only, supergroups are groups', () {
      final channel = mapChat(
        chat({'@type': 'chatTypeSupergroup', 'is_channel': true}),
        meId: 1,
      )!;
      expect(channel.kind, ChatKind.channel);
      expect(channel.canSend, isFalse);
      final group = mapChat(
        chat({'@type': 'chatTypeSupergroup', 'is_channel': false}),
        meId: 1,
      )!;
      expect(group.kind, ChatKind.group);
    });

    test(
      'lists secret chats with a marker, skips chats outside the main list',
      () {
        final secret = mapChat(chat({'@type': 'chatTypeSecret'}), meId: 1);
        expect(secret, isNotNull);
        expect(secret!.secret, isTrue);
        expect(
          mapChat(chat({'@type': 'chatTypeBasicGroupX'}), meId: 1),
          isNull,
        );
        expect(
          mapChat(
            chat({'@type': 'chatTypePrivate', 'user_id': 5}, order: '0'),
            meId: 1,
          ),
          isNull,
        );
      },
    );
  });

  group('mapContent service messages', () {
    test('giveaway and gift messages become readable text', () {
      final g = mapContent({
        '@type': 'messageGiveaway',
        'winner_count': 5,
        'prize': {'@type': 'giveawayPrizePremium', 'month_count': 3},
        'parameters': {'prize_description': 'Extra'},
      });
      expect(g.kind, MessageKind.text);
      expect(g.text, contains('Giveaway'));
      expect(g.text, contains('5 winners'));
      expect(g.text, contains('Extra'));
      final gift = mapContent({
        '@type': 'messageGift',
        'gift': {'star_count': 25},
        'text': {'text': 'Enjoy'},
      });
      expect(gift.text, contains('25 ★'));
      expect(gift.text, contains('Enjoy'));
      expect(
        mapContent({'@type': 'messageSomethingNew'}).kind,
        MessageKind.other,
      );
    });
  });

  group('mapContent', () {
    test('photo uses a mid-size preview and the largest as the file', () {
      final r = mapContent({
        '@type': 'messagePhoto',
        'caption': {'text': 'cap'},
        'photo': {
          'sizes': [
            {
              'width': 90,
              'height': 60,
              'photo': {'id': 1, 'size': 10},
            },
            {
              'width': 400,
              'height': 300,
              'photo': {'id': 2, 'size': 100},
            },
            {
              'width': 1280,
              'height': 960,
              'photo': {'id': 3, 'size': 1000},
            },
          ],
        },
      });
      expect(r.kind, MessageKind.photo);
      expect(r.text, 'cap');
      expect(r.attachment!.fileId, 3);
      expect(r.attachment!.previewFileId, 2);
    });

    test('document, sticker and unknown content', () {
      final doc = mapContent({
        '@type': 'messageDocument',
        'caption': {'text': ''},
        'document': {
          'file_name': 'a.pdf',
          'mime_type': 'application/pdf',
          'document': {'id': 9, 'size': 5},
        },
      });
      expect(doc.kind, MessageKind.document);
      expect(doc.attachment!.name, 'a.pdf');
      expect(mapContent({'@type': 'messageGame'}).kind, MessageKind.other);
      expect(mapContent(null).kind, MessageKind.other);
    });
  });

  group('mapMessage', () {
    test('maps direction, reply and sending state', () {
      final m = mapMessage({
        'id': 10,
        'chat_id': 7,
        'date': 1700000000,
        'is_outgoing': true,
        'reply_to': {'@type': 'messageReplyToMessage', 'message_id': 4},
        'sending_state': {'@type': 'messageSendingStatePending'},
        'content': {
          '@type': 'messageText',
          'text': {'text': 'yo'},
        },
      }, senderName: 'Me')!;
      expect(m.outgoing, isTrue);
      expect(m.replyToId, 4);
      expect(m.state, SendState.sending);
      expect(m.text, 'yo');
    });
  });

  group('mapScheduled', () {
    Map<String, dynamic> msg({Object? state, String text = 'later'}) => {
      'id': 77,
      'chat_id': 5,
      'scheduling_state': state,
      'content': {
        '@type': 'messageText',
        'text': {'@type': 'formattedText', 'text': text},
      },
    };

    test('reads the send time from scheduling_state', () {
      final m = mapScheduled(
        msg(
          state: {
            '@type': 'messageSchedulingStateSendAtDate',
            'send_date': 1800000000,
          },
        ),
      )!;
      expect(m.id, 77);
      expect(m.chatId, 5);
      expect(m.text, 'later');
      expect(m.kind, MessageKind.text);
      expect(m.sendAt, DateTime.fromMillisecondsSinceEpoch(1800000000 * 1000));
    });

    test('falls back to the requested time when the state is missing', () {
      final at = DateTime(2027);
      expect(mapScheduled(msg(), fallback: at)!.sendAt, at);
    });

    test('"send when online" messages are not supported', () {
      expect(
        mapScheduled(
          msg(state: {'@type': 'messageSchedulingStateSendWhenOnline'}),
        ),
        isNull,
      );
    });

    test('a message without ids is dropped', () {
      expect(mapScheduled({'content': {}}), isNull);
    });
  });

  group('Phase 24 mapping', () {
    test('reactions in the new and old TDLib shapes', () {
      final fresh = mapReactions({
        'reactions': [
          {
            'type': {'@type': 'reactionTypeEmoji', 'emoji': '👍'},
            'total_count': 3,
            'is_chosen': true,
          },
          {
            'type': {
              '@type': 'reactionTypeCustomEmoji',
              'custom_emoji_id': '1',
            },
            'total_count': 2,
          },
          {
            'type': {'@type': 'reactionTypeEmoji', 'emoji': '❤️'},
            'total_count': 0,
          },
        ],
      });
      expect(fresh, hasLength(1));
      expect(fresh.single.emoji, '👍');
      expect(fresh.single.count, 3);
      expect(fresh.single.mine, isTrue);
      final old = mapReactions({
        'reactions': [
          {'reaction': '😂', 'total_count': 1, 'is_chosen': false},
        ],
      });
      expect(old.single.emoji, '😂');
      expect(old.single.mine, isFalse);
      expect(mapReactions(null), isEmpty);
    });

    test('a message carries reactions and the pin flag', () {
      final m = mapMessage({
        'id': 1,
        'chat_id': 2,
        'is_pinned': true,
        'interaction_info': {
          'reactions': {
            'reactions': [
              {
                'type': {'@type': 'reactionTypeEmoji', 'emoji': '🙏'},
                'total_count': 1,
                'is_chosen': true,
              },
            ],
          },
        },
        'content': {
          '@type': 'messageText',
          'text': {'@type': 'formattedText', 'text': 'x'},
        },
      }, senderName: 'A')!;
      expect(m.pinned, isTrue);
      expect(m.reactions.single.emoji, '🙏');
      expect(m.copyWith(text: 'y').reactions, hasLength(1));
    });

    test('chat draft, auto-delete and unread mark', () {
      final chat = {
        'id': 9,
        'title': 'T',
        'type': {'@type': 'chatTypePrivate', 'user_id': 5},
        'positions': [
          {
            'list': {'@type': 'chatListMain'},
            'order': '10',
            'is_pinned': false,
          },
        ],
        'draft_message': {
          'input_message_text': {
            'text': {'text': 'half written'},
          },
        },
        'message_auto_delete_time': 86400,
        'is_marked_as_unread': true,
      };
      final s = mapChat(chat, meId: 1)!;
      expect(s.draft, 'half written');
      expect(s.autoDeleteSeconds, 86400);
      expect(s.markedUnread, isTrue);
      expect(draftText(null), '');
    });

    test('an archived chat is read through the archive position', () {
      final chat = {
        'id': 9,
        'title': 'T',
        'type': {'@type': 'chatTypePrivate', 'user_id': 5},
        'positions': [
          {
            'list': {'@type': 'chatListArchive'},
            'order': '7',
            'is_pinned': false,
          },
        ],
      };
      expect(mapChat(chat, meId: 1), isNull);
      expect(mapChat(chat, meId: 1, listType: 'chatListArchive')!.order, 7);
    });
  });
}
