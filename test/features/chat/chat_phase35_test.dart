import 'package:cloudora/domain/chat/chat_gateway.dart';
import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/chat_list_controller.dart';
import 'package:cloudora/features/chat/chats_tab.dart';
import 'package:cloudora/features/chat/conversation_view.dart';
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

Future<void> longPressBubble(WidgetTester tester, String text) async {
  final card = find
      .ancestor(of: find.text(text), matching: find.byType(Card))
      .first;
  await tester.longPressAt(tester.getTopLeft(card) + const Offset(3, 3));
}

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  group('messages', () {
    late FakeChatGateway g;

    Future<void> open(WidgetTester tester) async {
      tall(tester);
      await tester.pumpWidget(
        host(
          ConversationView(gateway: g, chat: summary(1), picker: FakePicker()),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    setUp(() {
      g = FakeChatGateway()
        ..chats = [summary(1, title: 'Ann'), summary(2, title: 'Team')]
        ..pages = [message(3, text: 'third'), message(2, text: 'plain')];
    });

    testWidgets('an incoming message can be deleted for me only', (
      tester,
    ) async {
      await open(tester);
      await longPressBubble(tester, 'plain');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('msg-delete')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('msg-delete-all')), findsNothing);
      await tester.tap(find.byKey(const Key('msg-delete-me')));
      await tester.pumpAndSettle();
      expect(g.deletedMessages.single.$1, 1);
      expect(g.deletedMessages.single.$2, [2]);
      expect(g.deletedMessages.single.$3, isFalse);
      expect(find.text('plain'), findsNothing);
    });

    testWidgets('select several, then delete them', (tester) async {
      await open(tester);
      await longPressBubble(tester, 'plain');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('msg-select')));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await tester.tap(find.byKey(const Key('select-3')));
      await tester.pump();
      expect(find.text('2 selected'), findsOneWidget);
      await tester.tap(find.byKey(const Key('select-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('msg-delete-me')));
      await tester.pumpAndSettle();
      expect(g.deletedMessages.single.$1, 1);
      expect(g.deletedMessages.single.$2, unorderedEquals([2, 3]));
      expect(
        find.byKey(const Key('select-count')),
        findsNothing,
        reason: 'selection ends',
      );
    });

    testWidgets('shows what the other person is doing and tells them we type', (
      tester,
    ) async {
      await open(tester);
      g.controller.add(const ChatActionChanged(1, ChatActionKind.typing));
      await tester.pump();
      await tester.pump();
      expect(find.text('typing…'), findsOneWidget);
      g.controller.add(const ChatActionChanged(1, null));
      await tester.pump();
      await tester.pump();
      expect(find.text('typing…'), findsNothing);

      await tester.enterText(find.byType(TextField), 'h');
      await tester.enterText(find.byType(TextField), 'hi');
      expect(g.typingCalls, 1, reason: 'not more than once every few seconds');
    });

    testWidgets('select, then forward', (tester) async {
      await open(tester);
      await longPressBubble(tester, 'plain');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('msg-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('select-forward')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('picker-chat-2')));
      await tester.pumpAndSettle();
      expect(g.forwarded.single.$2, [2]);
      expect(g.forwarded.single.$3, 2);
    });
  });

  group('chat list', () {
    testWidgets('delete chat asks first', (tester) async {
      tall(tester);
      final g = FakeChatGateway()..chats = [summary(1, title: 'Ann')];
      final c = ChatListController(g);
      await c.start();
      await tester.pumpWidget(
        host(ChatListView(controller: c, gateway: g, onOpen: (_) {})),
      );
      await tester.pump();
      await tester.longPress(find.text('Ann'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-action-delete')));
      await tester.pumpAndSettle();
      expect(g.deletedChats, isEmpty);
      await tester.tap(find.byKey(const Key('confirm-ok')));
      await tester.pumpAndSettle();
      expect(g.deletedChats, [1]);
      c.dispose();
    });

    testWidgets('the New menu offers group, channel and join', (tester) async {
      tall(tester);
      final g = FakeChatGateway()..chats = [summary(1, title: 'Ann')];
      final c = ChatListController(g);
      await c.start();
      ChatSummary? opened;
      await tester.pumpWidget(
        host(
          ChatListView(controller: c, gateway: g, onOpen: (x) => opened = x),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('chats-new')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('new-group')), findsOneWidget);
      expect(find.byKey(const Key('new-channel')), findsOneWidget);
      await tester.tap(find.byKey(const Key('new-join')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('new-text')),
        'https://t.me/+abc',
      );
      await tester.tap(find.byKey(const Key('new-text-ok')));
      await tester.pumpAndSettle();
      expect(g.joinedLinks, ['https://t.me/+abc']);
      expect(opened?.id, 79);
      c.dispose();
    });
  });
}
