import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/archived_chats_page.dart';
import 'package:cloudora/features/chat/chat_list_controller.dart';
import 'package:cloudora/features/chat/chat_search_page.dart';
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

/// Long-presses the bubble that holds [text], on its padding so the selectable
/// text inside does not take the gesture.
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
  group('chat list', () {
    testWidgets('archive from the long-press menu removes the chat', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway()
        ..chats = [summary(1, title: 'Ann'), summary(2, title: 'Bob')];
      final c = ChatListController(g);
      await c.start();
      await tester.pumpWidget(
        host(ChatListView(controller: c, gateway: g, onOpen: (_) {})),
      );
      await tester.pump();
      await tester.longPress(find.text('Ann'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-action-archive')));
      await tester.pumpAndSettle();
      expect(g.archiveCalls, [(1, true)]);
      expect(find.text('Ann'), findsNothing);
      expect(find.text('Bob'), findsOneWidget);
      c.dispose();
    });

    testWidgets('mark unread / read', (tester) async {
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
      await tester.tap(find.byKey(const Key('chat-action-unread')));
      await tester.pumpAndSettle();
      expect(g.unreadCalls, [(1, true)]);
      c.dispose();
    });

    testWidgets('a draft and a manual unread mark show in the list', (
      tester,
    ) async {
      tall(tester);
      final g = FakeChatGateway()
        ..chats = [
          summary(1, title: 'Ann', draft: 'half written'),
          summary(2, title: 'Bob', markedUnread: true),
        ];
      final c = ChatListController(g);
      await c.start();
      await tester.pumpWidget(
        host(ChatListView(controller: c, gateway: g, onOpen: (_) {})),
      );
      await tester.pump();
      expect(find.byKey(const Key('chat-draft')), findsOneWidget);
      expect(find.textContaining('half written'), findsOneWidget);
      expect(find.byKey(const Key('chat-marked-unread')), findsOneWidget);
      c.dispose();
    });

    testWidgets('archived page lists chats and moves one back', (tester) async {
      tall(tester);
      final g = FakeChatGateway()
        ..chats = []
        ..archived = [summary(7, title: 'Old')];
      final c = ChatListController(g);
      await c.start();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ArchivedChatsPage(controller: c, gateway: g, onOpen: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Old'), findsOneWidget);
      await tester.tap(find.byKey(const Key('unarchive-7')));
      await tester.pumpAndSettle();
      expect(g.archiveCalls, [(7, false)]);
      expect(find.byKey(const Key('archived-empty')), findsOneWidget);
      c.dispose();
    });
  });

  group('conversation', () {
    late FakeChatGateway g;

    ChatMessage msg(
      int id,
      String text, {
      List<MessageReaction> reactions = const [],
      bool pinned = false,
    }) => message(id, text: text).withReactions(reactions).withPinned(pinned);

    Future<void> open(WidgetTester tester, {ChatSummary? chat}) async {
      tall(tester);
      await tester.pumpWidget(
        host(
          ConversationView(
            gateway: g,
            chat: chat ?? summary(1),
            picker: FakePicker(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    setUp(() {
      g = FakeChatGateway()
        ..chats = [summary(1, title: 'Ann'), summary(2, title: 'Team')]
        ..pages = [
          msg(
            3,
            'see https://bit.ly/abc',
            reactions: const [
              MessageReaction(emoji: '👍', count: 2, mine: true),
            ],
            pinned: true,
          ),
          msg(2, 'plain'),
        ];
    });

    testWidgets('shows reactions, the pin mark and a link warning', (
      tester,
    ) async {
      await open(tester);
      expect(find.byKey(const Key('reaction-👍')), findsOneWidget);
      expect(find.text('👍 2'), findsOneWidget);
      expect(find.byKey(const Key('bubble-pinned')), findsOneWidget);
      expect(find.byKey(const Key('link-warning-shortener')), findsOneWidget);
    });

    testWidgets('tapping a reaction chip toggles it', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('reaction-👍')));
      await tester.pump();
      expect(g.reactionCalls.single, (1, 3, '👍', false));
    });

    testWidgets('long-press, quick reaction', (tester) async {
      await open(tester);
      await longPressBubble(tester, 'plain');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('react-❤️')));
      await tester.pumpAndSettle();
      expect(g.reactionCalls.single, (1, 2, '❤️', true));
    });

    testWidgets('forward to another chat', (tester) async {
      await open(tester);
      await longPressBubble(tester, 'plain');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('msg-forward')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('picker-chat-1')),
        findsNothing,
        reason: 'the open chat is not offered',
      );
      await tester.tap(find.byKey(const Key('picker-chat-2')));
      await tester.pumpAndSettle();
      expect(g.forwarded.single.$1, 1);
      expect(g.forwarded.single.$2, [2]);
      expect(g.forwarded.single.$3, 2);
      expect(find.textContaining('Forwarded to Team'), findsOneWidget);
    });

    testWidgets('pin from the menu', (tester) async {
      await open(tester);
      await longPressBubble(tester, 'plain');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('msg-pin')));
      await tester.pumpAndSettle();
      expect(g.pinnedMessages.single, (1, 2, true));
    });

    testWidgets('clear history for me', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('chat-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-clear')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('clear-all')),
        findsOneWidget,
        reason: 'private chat',
      );
      await tester.tap(find.byKey(const Key('clear-me')));
      await tester.pumpAndSettle();
      expect(g.clearCalls.single, (1, false));
      expect(find.text('plain'), findsNothing);
    });

    testWidgets('auto-delete timer', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('chat-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-autodelete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('autodelete-2')));
      await tester.pumpAndSettle();
      expect(g.autoDeleteCalls.single.$2, const Duration(days: 7));
    });

    testWidgets('the draft fills the message box and is saved on leaving', (
      tester,
    ) async {
      await open(tester, chat: summary(1, draft: 'half'));
      expect(find.text('half'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'half more');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(g.drafts[1], 'half more');
    });

    testWidgets('a read-only chat offers no reaction row', (tester) async {
      await open(tester, chat: summary(1, canSend: false));
      await longPressBubble(tester, 'plain');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('react-👍')), findsNothing);
      expect(find.byKey(const Key('msg-pin')), findsNothing);
      expect(find.byKey(const Key('msg-forward')), findsOneWidget);
    });
  });

  testWidgets('search filter chips call the gateway with the filter', (
    tester,
  ) async {
    tall(tester);
    final g = FakeChatGateway()..pages = [message(1, text: 'photo caption')];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ChatSearchPage(gateway: g, chat: summary(1), onOpen: (_) {}),
      ),
    );
    await tester.tap(find.byKey(const Key('search-filter-photos')));
    await tester.pump();
    await tester.pump();
    expect(g.searchFilters, [MessageFilter.photos]);
  });
}
