import 'dart:async';

import 'package:cloudora/domain/chat/chat_gateway.dart';
import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/domain/chat/schedule_rules.dart';
import 'package:cloudora/features/chat/conversation_controller.dart';
import 'package:cloudora/features/chat/conversation_view.dart';
import 'package:cloudora/features/chat/group_info_controller.dart';
import 'package:cloudora/features/chat/group_info_page.dart';
import 'package:cloudora/features/security/notification_scopes_page.dart';
import 'package:cloudora/integrations/telegram/tdlib_chat_gateway.dart';
import 'package:cloudora/integrations/telegram/tdlib_chat_mapper.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';
import '../../support/files_fixture.dart';

Widget host(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> longPressBubble(WidgetTester tester, String text) async {
  final card = find
      .ancestor(of: find.text(text), matching: find.byType(Card))
      .first;
  await tester.longPressAt(tester.getTopLeft(card) + const Offset(3, 3));
}

void main() {
  group('mapper', () {
    test('poll, location, venue and contact become readable text', () {
      final poll = mapContent({
        '@type': 'messagePoll',
        'poll': {
          'question': {'text': 'Lunch?'},
          'options': [
            {
              'text': {'text': 'Rice'},
              'vote_percentage': 60,
            },
            {'text': 'Noodles', 'vote_percentage': 40},
          ],
        },
      });
      expect(poll.kind, MessageKind.text);
      expect(poll.text, '📊 Lunch?\n• Rice (60%)\n• Noodles (40%)');
      final loc = mapContent({
        '@type': 'messageLocation',
        'location': {'latitude': 23.8103, 'longitude': 90.4125},
      });
      expect(loc.text, '📍 23.81030, 90.41250');
      final venue = mapContent({
        '@type': 'messageVenue',
        'venue': {
          'title': 'Cafe',
          'address': 'Road 1',
          'location': {'latitude': 1.0, 'longitude': 2.0},
        },
      });
      expect(venue.text, startsWith('📍 Cafe\nRoad 1'));
      final contact = mapContent({
        '@type': 'messageContact',
        'contact': {
          'first_name': 'Ann',
          'last_name': 'Lee',
          'phone_number': '+880123',
        },
      });
      expect(contact.text, '👤 Ann Lee\n+880123');
    });

    test('secret chats are listed with a marker and the user id', () {
      final s = mapChat({
        'id': 5,
        'title': 'Ann',
        'type': {'@type': 'chatTypeSecret', 'secret_chat_id': 1, 'user_id': 9},
        'positions': [
          {
            'list': {'@type': 'chatListMain'},
            'order': '10',
            'is_pinned': false,
          },
        ],
      }, meId: 1);
      expect(s, isNotNull);
      expect(s!.secret, isTrue);
      expect(s.userId, 9);
      expect(s.kind, ChatKind.person);
    });

    test('rights are read for creator, admin and plain member', () {
      expect(
        TdlibChatGateway.rightsOf({
          '@type': 'chatMemberStatusCreator',
        }).canEditInfo,
        isTrue,
      );
      final admin = TdlibChatGateway.rightsOf({
        '@type': 'chatMemberStatusAdministrator',
        'rights': {
          'can_change_info': false,
          'can_restrict_members': true,
          'can_invite_users': true,
        },
      });
      expect(admin.isAdmin, isTrue);
      expect(admin.canEditInfo, isFalse);
      expect(admin.canRestrict, isTrue);
      final member = TdlibChatGateway.rightsOf({
        '@type': 'chatMemberStatusMember',
      });
      expect(member.isAdmin, isFalse);
      expect(member.canInvite, isFalse);
      expect(
        TdlibChatGateway.rightsOf({'@type': 'chatMemberStatusLeft'}).isMember,
        isFalse,
      );
    });
  });

  group('schedule rules', () {
    test('daily and weekly occurrences keep the clock time', () {
      final now = DateTime(2026, 3, 1, 8);
      final first = DateTime(2026, 3, 2, 9, 30);
      final daily = ScheduleRules.occurrences(first, Repeat.daily, 3, now);
      expect(daily, [
        DateTime(2026, 3, 2, 9, 30),
        DateTime(2026, 3, 3, 9, 30),
        DateTime(2026, 3, 4, 9, 30),
      ]);
      final weekly = ScheduleRules.occurrences(first, Repeat.weekly, 2, now);
      expect(weekly.last, DateTime(2026, 3, 9, 9, 30));
    });

    test('count is capped and copies beyond a year are dropped', () {
      final now = DateTime(2026, 3, 1, 8);
      expect(
        ScheduleRules.occurrences(DateTime(2026, 3, 2), Repeat.daily, 99, now),
        hasLength(10),
      );
      final late = DateTime(2027, 2, 20, 9);
      expect(
        ScheduleRules.occurrences(late, Repeat.weekly, 5, now).length,
        lessThan(5),
      );
      expect(ScheduleRules.occurrences(now, Repeat.daily, 3, now), isEmpty);
    });
  });

  group('conversation controller extras', () {
    late FakeChatGateway g;
    late ConversationController c;
    setUp(() async {
      g = FakeChatGateway()..chats = [summary(1)];
      c = ConversationController(g, summary(1));
      await c.start();
    });
    tearDown(() => c.dispose());

    test('translate returns the translation or sets a notice', () async {
      expect(await c.translate(message(1, text: 'hola'), 'en'), '[en] hola');
      expect(g.translateCalls, [('hola', 'en')]);
      g.failExtra = true;
      expect(await c.translate(message(1, text: 'hola'), 'en'), isNull);
      expect(c.notice, ConversationNotice.translateFailed);
      expect(await c.translate(message(2, text: '  '), 'en'), isNull);
    });

    test('save to Saved Messages forwards to the saved chat', () async {
      expect(await c.saveToSaved(message(5)), isTrue);
      expect(g.forwarded.single.$1, 1);
      expect(g.forwarded.single.$2, [5]);
      expect(g.forwarded.single.$3, 777);
      g.savedId = null;
      expect(await c.saveToSaved(message(6)), isFalse);
      expect(c.notice, ConversationNotice.actionFailed);
    });

    test('repeating schedule creates one message per occurrence', () async {
      final now = DateTime(2026, 3, 1, 8);
      final n = await c.scheduleRepeating(
        'hi',
        DateTime(2026, 3, 2, 9),
        Repeat.daily,
        3,
        now: now,
      );
      expect(n, 3);
      expect(g.scheduledBy[1], hasLength(3));
      expect(c.scheduledMessages, hasLength(3));
    });

    test('repeating schedule too close in time is refused', () async {
      final now = DateTime(2026, 3, 1, 8);
      expect(
        await c.scheduleRepeating('hi', now, Repeat.daily, 3, now: now),
        0,
      );
      expect(c.notice, ConversationNotice.scheduleTooSoon);
      expect(g.scheduledBy[1], isNull);
    });

    test('poll needs a question and two options', () async {
      expect(await c.sendPoll('Q', ['a']), isFalse);
      expect(await c.sendPoll('', ['a', 'b']), isFalse);
      expect(await c.sendPoll('Q', ['a', ' ', 'b'], multiple: true), isTrue);
      expect(g.polls.single.$3, ['a', 'b']);
      expect(g.polls.single.$5, isTrue);
      expect(c.messages.last.text, 'Q');
    });

    test('contact card needs a name and a phone', () async {
      expect(await c.sendContact('', 'Ann'), isFalse);
      expect(await c.sendContact('+880', 'Ann', lastName: 'Lee'), isTrue);
      expect(g.contactsSent.single.$2, '+880');
      expect(g.contactsSent.single.$4, 'Lee');
    });
  });

  group('group info controller', () {
    late FakeChatGateway g;
    late GroupInfoController c;
    const admin = MyChatRights(
      isAdmin: true,
      canEditInfo: true,
      canRestrict: true,
      canInvite: true,
    );
    ChatMember member(
      int id,
      String name, [
      MemberRole role = MemberRole.member,
    ]) => ChatMember(userId: id, name: name, role: role);

    setUp(() {
      g = FakeChatGateway()
        ..detailsValue = const ChatDetails(
          title: 'Team',
          description: 'Hi',
          memberCount: 3,
          rights: admin,
        )
        ..memberList = [
          member(1, 'Ann'),
          member(2, 'Bob'),
          member(3, 'Cy', MemberRole.admin),
        ];
      c = GroupInfoController(g, summary(10, title: 'Team'));
    });
    tearDown(() => c.dispose());

    test('load fills details and members, search filters', () async {
      await c.load();
      expect(c.status, GroupInfoStatus.ready);
      expect(c.members, hasLength(3));
      await c.search('bo');
      expect(c.members.map((m) => m.name), ['Bob']);
    });

    test('load failure sets error status', () async {
      g.failExtra = true;
      await c.load();
      expect(c.status, GroupInfoStatus.error);
    });

    test('rename and description need the right', () async {
      await c.load();
      expect(await c.rename('New'), isTrue);
      expect(g.titles[10], 'New');
      expect(await c.setDescription(' About '), isTrue);
      expect(g.descriptions[10], 'About');
      g.detailsValue = const ChatDetails(
        title: 'Team',
        description: '',
        memberCount: 1,
        rights: MyChatRights(),
      );
      await c.load();
      expect(await c.rename('x'), isFalse);
      expect(g.titles[10], 'New');
    });

    test('remove and ban members, never admins', () async {
      await c.load();
      expect(await c.remove(member(1, 'Ann')), isTrue);
      expect(await c.remove(member(2, 'Bob'), ban: true), isTrue);
      expect(await c.remove(member(3, 'Cy', MemberRole.admin)), isFalse);
      expect(g.removeCalls, [(10, 1, false), (10, 2, true)]);
      expect(c.members.map((m) => m.userId), [3]);
    });

    test('slow mode accepts only Telegram steps', () async {
      await c.load();
      expect(await c.setSlowMode(45), isFalse);
      expect(await c.setSlowMode(60), isTrue);
      expect(g.slowCalls, [(10, 60)]);
    });

    test('invite link and leave', () async {
      await c.load();
      expect(await c.inviteLink(), 'https://t.me/+example10');
      expect(await c.leave(), isTrue);
      expect(g.leaveCalls, [10]);
      g.failExtra = true;
      expect(await c.leave(), isFalse);
      expect(c.notice, GroupInfoNotice.actionFailed);
    });
  });

  group('TDLib gateway requests', () {
    late List<Map<String, dynamic>> sent;
    late Map<String, Map<String, dynamic>> replies;
    late StreamController<Map<String, dynamic>> updates;
    late TdlibChatGateway g;

    setUp(() {
      sent = [];
      replies = {
        'getMe': {'@type': 'user', 'id': 42},
        'createPrivateChat': {
          '@type': 'chat',
          'id': 42,
          'title': 'Me',
          'type': {'@type': 'chatTypePrivate', 'user_id': 42},
        },
      };
      updates = StreamController<Map<String, dynamic>>.broadcast();
      g = TdlibChatGateway(
        request: (r, {Duration? timeout}) async {
          sent.add(r);
          return replies[r['@type']] ?? <String, dynamic>{'@type': 'ok'};
        },
        updates: updates.stream,
        storageChatId: () async => null,
        retryDelay: Duration.zero,
      );
    });
    tearDown(() async {
      await g.dispose();
      await updates.close();
    });

    test('translate sends formattedText and reads the result', () async {
      replies['translateText'] = {'@type': 'formattedText', 'text': 'Hello'};
      expect(await g.translate('Hola', 'en'), 'Hello');
      expect(sent.last['@type'], 'translateText');
      expect(sent.last['to_language_code'], 'en');
      replies['translateText'] = {'@type': 'formattedText', 'text': ''};
      await expectLater(g.translate('x', 'en'), throwsA(anything));
    });

    test('saved messages id comes from our own private chat', () async {
      expect(await g.savedMessagesId(), 42);
      expect(
        sent.map((r) => r['@type']),
        containsAll(['getMe', 'createPrivateChat']),
      );
    });

    test('scope notification settings keep the other fields', () async {
      replies['getScopeNotificationSettings'] = {
        '@type': 'scopeNotificationSettings',
        'mute_for': 0,
        'show_preview': true,
      };
      expect(await g.scopeMuted(NotifyScope.groups), isFalse);
      expect(sent.last['scope'], {
        '@type': 'notificationSettingsScopeGroupChats',
      });
      await g.setScopeMuted(NotifyScope.channels, true);
      final set = sent.last;
      expect(set['@type'], 'setScopeNotificationSettings');
      expect(set['scope'], {'@type': 'notificationSettingsScopeChannelChats'});
      expect((set['notification_settings'] as Map)['show_preview'], true);
      expect(
        (set['notification_settings'] as Map)['mute_for'],
        muteForever.inSeconds,
      );
    });

    test('poll and contact use their input message types', () async {
      replies['sendMessage'] = {
        '@type': 'message',
        'id': 7,
        'chat_id': 1,
        'is_outgoing': true,
        'date': 1,
        'content': {
          '@type': 'messageText',
          'text': {'text': 'x'},
        },
      };
      await g.sendPoll(1, 'Q', ['a', 'b'], anonymous: false, multiple: true);
      var content = sent.last['input_message_content'] as Map;
      expect(content['@type'], 'inputMessagePoll');
      expect(content['is_anonymous'], false);
      expect((content['type'] as Map)['allow_multiple_answers'], true);
      expect((content['options'] as List), hasLength(2));
      await g.sendContact(1, phone: '+880', firstName: 'Ann');
      content = sent.last['input_message_content'] as Map;
      expect(content['@type'], 'inputMessageContact');
      expect((content['contact'] as Map)['phone_number'], '+880');
    });

    test('member management requests', () async {
      replies['getChat'] = {
        '@type': 'chat',
        'id': 10,
        'title': 'T',
        'type': {
          '@type': 'chatTypeSupergroup',
          'supergroup_id': 3,
          'is_channel': false,
        },
      };
      await g.removeMember(10, 5);
      final types = sent.map((r) => r['@type']).toList();
      expect(
        types.where((t) => t == 'setChatMemberStatus'),
        hasLength(2),
      ); // ban then lift
      sent.clear();
      await g.removeMember(10, 5, ban: true);
      expect(
        sent.where((r) => r['@type'] == 'setChatMemberStatus'),
        hasLength(1),
      );
      expect((sent.last['status'] as Map)['@type'], 'chatMemberStatusBanned');
      await g.unbanMember(10, 5);
      expect((sent.last['status'] as Map)['@type'], 'chatMemberStatusLeft');
      await g.setSlowMode(10, 30);
      expect(sent.last['@type'], 'setChatSlowModeDelay');
      expect(sent.last['slow_mode_delay'], 30);
      await g.leave(10);
      expect(sent.last['@type'], 'leaveChat');
      await g.setTitle(10, 'N');
      expect(sent.last['title'], 'N');
      await g.setDescription(10, 'D');
      expect(sent.last['description'], 'D');
    });

    test('invite link and secret chat', () async {
      replies['createChatInviteLink'] = {
        '@type': 'chatInviteLink',
        'invite_link': 'https://t.me/+abc',
      };
      expect(await g.createInviteLink(10), 'https://t.me/+abc');
      replies['createNewSecretChat'] = {
        '@type': 'chat',
        'id': 88,
        'title': 'Ann',
        'type': {'@type': 'chatTypeSecret', 'secret_chat_id': 2, 'user_id': 9},
      };
      final s = await g.createSecretChat(9);
      expect(s?.secret, isTrue);
      final req = sent.firstWhere((r) => r['@type'] == 'createNewSecretChat');
      expect(req['user_id'], 9);
    });

    test(
      'details of a supergroup read description, count and rights',
      () async {
        replies['getChat'] = {
          '@type': 'chat',
          'id': 10,
          'title': 'T',
          'type': {
            '@type': 'chatTypeSupergroup',
            'supergroup_id': 3,
            'is_channel': false,
          },
        };
        replies['getSupergroup'] = {
          '@type': 'supergroup',
          'status': {'@type': 'chatMemberStatusCreator', 'is_member': true},
        };
        replies['getSupergroupFullInfo'] = {
          '@type': 'supergroupFullInfo',
          'description': 'About',
          'member_count': 12,
          'slow_mode_delay': 30,
        };
        final d = await g.details(10);
        expect(d.description, 'About');
        expect(d.memberCount, 12);
        expect(d.slowModeSeconds, 30);
        expect(d.rights.canRestrict, isTrue);
      },
    );
  });

  group('bot commands', () {
    test('controller loads commands and survives a failure', () async {
      final g = FakeChatGateway()
        ..botCommandList = const [
          BotCommand(command: 'start', description: 'Begin'),
        ];
      final c = ConversationController(g, summary(1));
      await c.start();
      await Future<void>.delayed(Duration.zero);
      expect(c.botCommands.single.command, 'start');
      c.dispose();
      final bad = FakeChatGateway()..failExtra = true;
      final c2 = ConversationController(bad, summary(1));
      await c2.start();
      await Future<void>.delayed(Duration.zero);
      expect(c2.botCommands, isEmpty);
      c2.dispose();
    });

    test('secret chats and groups never ask for bot commands', () async {
      final g = FakeChatGateway()
        ..botCommandList = const [
          BotCommand(command: 'start', description: ''),
        ];
      final c = ConversationController(g, summary(1, secret: true));
      await c.start();
      await Future<void>.delayed(Duration.zero);
      expect(c.botCommands, isEmpty);
      c.dispose();
    });

    test('TDLib: only bots give commands', () async {
      final sent = <Map<String, dynamic>>[];
      final replies = <String, Map<String, dynamic>>{
        'getChat': {
          '@type': 'chat',
          'id': 5,
          'title': 'Bot',
          'type': {'@type': 'chatTypePrivate', 'user_id': 77},
        },
        'getUser': {
          '@type': 'user',
          'type': {'@type': 'userTypeBot'},
        },
        'getUserFullInfo': {
          '@type': 'userFullInfo',
          'bot_info': {
            'commands': [
              {'command': 'help', 'description': 'Help me'},
              {'command': '', 'description': 'skip'},
            ],
          },
        },
      };
      final updates = StreamController<Map<String, dynamic>>.broadcast();
      final g = TdlibChatGateway(
        request: (r, {Duration? timeout}) async {
          sent.add(r);
          return replies[r['@type']] ?? <String, dynamic>{'@type': 'ok'};
        },
        updates: updates.stream,
        storageChatId: () async => null,
      );
      final cmds = await g.botCommands(5);
      expect(cmds.map((c) => c.command), ['help']);
      replies['getUser'] = {
        '@type': 'user',
        'type': {'@type': 'userTypeRegular'},
      };
      expect(await g.botCommands(5), isEmpty);
      await g.dispose();
      await updates.close();
    });

    testWidgets('picking a command fills the message box', (tester) async {
      tall(tester);
      final g = FakeChatGateway()
        ..botCommandList = const [
          BotCommand(command: 'start', description: 'Begin'),
        ];
      await tester.pumpWidget(
        host(
          ConversationView(gateway: g, chat: summary(1), picker: FakePicker()),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('bot-commands')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bot-cmd-start')));
      await tester.pumpAndSettle();
      expect(find.text('/start '), findsOneWidget);
    });
  });

  group('widgets', () {
    testWidgets('message menu: translate shows the result', (tester) async {
      tall(tester);
      final g = FakeChatGateway()..pages = [message(1, text: 'hola')];
      await tester.pumpWidget(
        host(
          ConversationView(gateway: g, chat: summary(1), picker: FakePicker()),
        ),
      );
      await tester.pump();
      await tester.pump();
      await longPressBubble(tester, 'hola');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('msg-translate')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('translation-text')), findsOneWidget);
      expect(find.text('[en] hola'), findsOneWidget);
    });

    testWidgets('message menu: save to Saved Messages forwards', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway()..pages = [message(1, text: 'hola')];
      await tester.pumpWidget(
        host(
          ConversationView(gateway: g, chat: summary(1), picker: FakePicker()),
        ),
      );
      await tester.pump();
      await tester.pump();
      await longPressBubble(tester, 'hola');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('msg-save-saved')));
      await tester.pumpAndSettle();
      expect(g.forwarded.single.$3, 777);
    });

    testWidgets('secret chat hides forward, reactions and schedule', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway()..pages = [message(1, text: 'hola')];
      await tester.pumpWidget(
        host(
          ConversationView(
            gateway: g,
            chat: summary(1, secret: true),
            picker: FakePicker(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('secret-lock')), findsOneWidget);
      expect(find.byKey(const Key('chat-schedule')), findsNothing);
      await longPressBubble(tester, 'hola');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('msg-forward')), findsNothing);
      expect(find.byKey(const Key('msg-save-saved')), findsNothing);
      expect(find.byKey(const Key('react-👍')), findsNothing);
      expect(find.byKey(const Key('msg-translate')), findsOneWidget);
    });

    testWidgets('poll dialog sends a poll', (tester) async {
      tall(tester);
      final g = FakeChatGateway();
      await tester.pumpWidget(
        host(
          ConversationView(gateway: g, chat: summary(1), picker: FakePicker()),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-poll')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('poll-send')))
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byKey(const Key('poll-question')), 'Lunch?');
      await tester.enterText(find.byKey(const Key('poll-option-0')), 'Rice');
      await tester.enterText(find.byKey(const Key('poll-option-1')), 'Noodles');
      await tester.pump();
      await tester.tap(find.byKey(const Key('poll-send')));
      await tester.pumpAndSettle();
      expect(g.polls.single.$2, 'Lunch?');
      expect(g.polls.single.$3, ['Rice', 'Noodles']);
    });

    testWidgets('contact dialog sends a contact card', (tester) async {
      tall(tester);
      final g = FakeChatGateway();
      await tester.pumpWidget(
        host(
          ConversationView(gateway: g, chat: summary(1), picker: FakePicker()),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-contact')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('contact-first')), 'Ann');
      await tester.enterText(find.byKey(const Key('contact-phone')), '+8801');
      await tester.pump();
      await tester.tap(find.byKey(const Key('contact-send')));
      await tester.pumpAndSettle();
      expect(g.contactsSent.single, (1, '+8801', 'Ann', ''));
    });

    testWidgets('group info page shows members and admin tools', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway()
        ..detailsValue = const ChatDetails(
          title: 'Team',
          description: 'About us',
          memberCount: 2,
          rights: MyChatRights(
            isAdmin: true,
            canEditInfo: true,
            canRestrict: true,
            canInvite: true,
          ),
        )
        ..memberList = const [
          ChatMember(userId: 1, name: 'Ann', role: MemberRole.member),
          ChatMember(userId: 2, name: 'Bob', role: MemberRole.owner),
        ];
      final chat = ChatSummary(
        id: 10,
        title: 'Team',
        kind: ChatKind.group,
        lastKind: null,
        lastText: '',
        lastDate: null,
        unread: 0,
        muted: false,
        pinned: false,
        order: 1,
        avatarFileId: null,
        canSend: true,
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: GroupInfoPage(gateway: g, chat: chat),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('About us'), findsOneWidget);
      expect(find.byKey(const Key('member-1')), findsOneWidget);
      expect(find.byKey(const Key('group-slow')), findsOneWidget);
      expect(find.byKey(const Key('group-invite')), findsOneWidget);
      // remove a plain member from the long-press menu
      await tester.longPress(find.byKey(const Key('member-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('member-remove')));
      await tester.pumpAndSettle();
      expect(g.removeCalls, [(10, 1, false)]);
      expect(find.byKey(const Key('member-1')), findsNothing);
      // the owner has no menu
      await tester.longPress(find.byKey(const Key('member-2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('member-remove')), findsNothing);
    });

    testWidgets('leaving asks first and then calls leave', (tester) async {
      tall(tester);
      final g = FakeChatGateway();
      var left = false;
      final chat = summary(10, title: 'Team');
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => GroupInfoPage(
                    gateway: g,
                    chat: chat,
                    onLeft: () => left = true,
                  ),
                ),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('group-leave')));
      await tester.pumpAndSettle();
      expect(g.leaveCalls, isEmpty);
      await tester.tap(find.byKey(const Key('leave-confirm')));
      await tester.pumpAndSettle();
      expect(g.leaveCalls, [10]);
      expect(left, isTrue);
    });

    testWidgets(
      'notification scopes page loads and saves, rolls back on failure',
      (tester) async {
        tall(tester);
        final g = FakeChatGateway()..scopes[NotifyScope.groups] = true;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NotificationScopesPage(gatewayFactory: () => g),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<SwitchListTile>(find.byKey(const Key('scope-groups')))
              .value,
          isFalse,
        );
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const Key('scope-privateChats')),
              )
              .value,
          isTrue,
        );
        await tester.tap(find.byKey(const Key('scope-privateChats')));
        await tester.pumpAndSettle();
        expect(g.scopes[NotifyScope.privateChats], isTrue);
        g.failExtra = true;
        await tester.tap(find.byKey(const Key('scope-channels')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<SwitchListTile>(find.byKey(const Key('scope-channels')))
              .value,
          isTrue,
        );
      },
    );
  });
}
