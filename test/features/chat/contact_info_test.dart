import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/contact_info_page.dart';
import 'package:cloudora/features/chat/conversation_view.dart';
import 'package:cloudora/integrations/telegram/tdlib_chat_gateway.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';
import '../../support/files_fixture.dart';

Widget host(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  group('TDLib contact profile', () {
    late List<Map<String, dynamic>> sent;
    late Map<String, Map<String, dynamic>> replies;
    late TdlibChatGateway g;
    setUp(() {
      sent = [];
      replies = {
        'getChat': {
          '@type': 'chat',
          'id': 7,
          'title': 'Ann',
          'type': {'@type': 'chatTypePrivate', 'user_id': 5},
        },
        'getUser': {
          '@type': 'user',
          'id': 5,
          'first_name': 'Ann',
          'last_name': 'Lee',
          'phone_number': '8801712345678',
          'is_contact': true,
          'usernames': {
            'active_usernames': ['annlee'],
          },
          'status': {'@type': 'userStatusRecently'},
          'type': {'@type': 'userTypeRegular'},
        },
        'getUserFullInfo': {
          '@type': 'userFullInfo',
          'bio': {'@type': 'formattedText', 'text': 'Hello there'},
          'block_list': {'@type': 'blockListMain'},
        },
      };
      g = TdlibChatGateway(
        request: (r, {Duration? timeout}) async {
          sent.add(r);
          return replies[r['@type']] ?? <String, dynamic>{'@type': 'ok'};
        },
        updates: const Stream.empty(),
        storageChatId: () async => null,
      );
    });

    test('reads name, phone, username, bio, status and block state', () async {
      final p = await g.contactProfile(7);
      expect(p.userId, 5);
      expect(p.name, 'Ann Lee');
      expect(p.phone, '+8801712345678');
      expect(p.username, 'annlee');
      expect(p.bio, 'Hello there');
      expect(p.presence, PresenceKind.recently);
      expect(p.isContact, isTrue);
      expect(p.blocked, isTrue);
      expect(p.isBot, isFalse);
    });

    test('block and unblock use the main block list', () async {
      await g.setBlocked(5, blocked: true);
      expect(sent.last['@type'], 'setMessageSenderBlockList');
      expect((sent.last['block_list'] as Map)['@type'], 'blockListMain');
      await g.setBlocked(5, blocked: false);
      expect(sent.last.containsKey('block_list'), isFalse);
    });
  });

  group('contact page', () {
    testWidgets('tapping the photo in the chat header opens the contact page', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway()
        ..contactValue = const ContactProfile(
          userId: 5,
          name: 'Ann Lee',
          username: 'annlee',
          phone: '+8801712345678',
          bio: 'Hello there',
          presence: PresenceKind.online,
        );
      await tester.pumpWidget(
        host(
          Scaffold(
            body: ConversationView(
              gateway: g,
              chat: summary(1, title: 'Ann', userId: 5),
              picker: FakePicker(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-header-info')));
      await tester.pumpAndSettle();
      expect(find.byType(ContactInfoPage), findsOneWidget);
      expect(find.byKey(const Key('contact-name')), findsOneWidget);
      expect(find.text('Ann Lee'), findsOneWidget);
      expect(find.text('+8801712345678'), findsOneWidget);
      expect(find.text('@annlee'), findsOneWidget);
      expect(find.text('Hello there'), findsOneWidget);
      expect(find.text('online'), findsOneWidget);
    });

    testWidgets('block and unblock, mute toggle', (tester) async {
      tall(tester);
      final g = FakeChatGateway();
      await tester.pumpWidget(
        host(
          ContactInfoPage(
            gateway: g,
            chat: summary(1, title: 'Ann', userId: 5),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('contact-block')));
      await tester.pumpAndSettle();
      expect(g.blockedCalls, [(5, true)]);
      expect(find.text('Unblock user'), findsOneWidget);
      await tester.tap(find.byKey(const Key('contact-block')));
      await tester.pumpAndSettle();
      expect(g.blockedCalls.last, (5, false));

      await tester.tap(find.byKey(const Key('contact-mute')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mute-choice-forever')));
      await tester.pumpAndSettle();
      expect(g.muteCalls.last.$2, isNotNull);
      expect(find.text('Unmute'), findsOneWidget);
    });

    testWidgets('a failed load says so', (tester) async {
      tall(tester);
      final g = FakeChatGateway()..failExtra = true;
      await tester.pumpWidget(
        host(ContactInfoPage(gateway: g, chat: summary(1, userId: 5))),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('contact-failed')), findsOneWidget);
    });
  });
}
