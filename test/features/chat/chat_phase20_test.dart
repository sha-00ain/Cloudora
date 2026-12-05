import 'package:cloudora/domain/chat/chat_gateway.dart';
import 'package:cloudora/features/chat/chat_list_controller.dart';
import 'package:cloudora/features/chat/chats_tab.dart';
import 'package:cloudora/features/chat/conversation_controller.dart';
import 'package:cloudora/features/chat/scheduled_page.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

void main() {
  final now = DateTime(2026, 11, 9, 10);

  group('ChatListController actions', () {
    test(
      'mute, unmute and pin go to the gateway; a refusal returns false',
      () async {
        final g = FakeChatGateway()..chats = [summary(1)];
        final c = ChatListController(g);
        await c.start();
        final chat = c.chats.single;

        expect(await c.setMuted(chat, const Duration(hours: 8)), isTrue);
        expect(await c.setMuted(chat, null), isTrue);
        expect(await c.setPinned(chat, true), isTrue);
        expect(g.muteCalls, [(1, const Duration(hours: 8)), (1, null)]);
        expect(g.pinCalls, [(1, true)]);

        g.failAction = true;
        expect(await c.setPinned(chat, false), isFalse);
        expect(await c.setMuted(chat, muteForever), isFalse);
        c.dispose();
      },
    );
  });

  group('ConversationController scheduling', () {
    ConversationController make(FakeChatGateway g, {bool canSend = true}) =>
        ConversationController(g, summary(1, canSend: canSend));

    test('schedules, lists soonest first and deletes', () async {
      final g = FakeChatGateway();
      final c = make(g);
      final later = now.add(const Duration(days: 2));
      final sooner = now.add(const Duration(hours: 3));
      expect(await c.schedule('b', later, now: now), isTrue);
      expect(await c.schedule('a', sooner, now: now), isTrue);
      expect(c.scheduledMessages.map((m) => m.text), ['a', 'b']);

      await c.loadScheduled();
      expect(c.scheduledMessages.map((m) => m.text), ['a', 'b']);

      await c.deleteScheduled(c.scheduledMessages.first);
      expect(c.scheduledMessages.map((m) => m.text), ['b']);
      expect(g.scheduledBy[1]!.map((m) => m.text), ['b']);
      c.dispose();
    });

    test(
      'a time that is too close is refused without calling Telegram',
      () async {
        final g = FakeChatGateway();
        final c = make(g);
        expect(
          await c.schedule('x', now.add(const Duration(seconds: 20)), now: now),
          isFalse,
        );
        expect(c.takeNotice(), ConversationNotice.scheduleTooSoon);
        expect(g.scheduledBy, isEmpty);
        c.dispose();
      },
    );

    test('empty text and read-only chats are ignored', () async {
      final g = FakeChatGateway();
      final at = now.add(const Duration(hours: 2));
      final c = make(g);
      expect(await c.schedule('   ', at, now: now), isFalse);
      c.dispose();
      final ro = make(g, canSend: false);
      expect(await ro.schedule('hi', at, now: now), isFalse);
      expect(g.scheduledBy, isEmpty);
      ro.dispose();
    });

    test(
      'a Telegram failure is a notice, and loading failure is flagged',
      () async {
        final g = FakeChatGateway()..failSchedule = true;
        final c = make(g);
        expect(
          await c.schedule('x', now.add(const Duration(hours: 2)), now: now),
          isFalse,
        );
        expect(c.takeNotice(), ConversationNotice.scheduleFailed);
        await c.loadScheduled();
        expect(c.scheduledFailed, isTrue);
        c.dispose();
      },
    );
  });

  Widget host(Widget child) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets('scheduled page lists messages and deletes one', (tester) async {
    final g = FakeChatGateway();
    final c = ConversationController(g, summary(1));
    await c.schedule('first', DateTime.now().add(const Duration(days: 1)));
    await c.schedule('second', DateTime.now().add(const Duration(days: 2)));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ScheduledPage(controller: c),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('first'), findsOneWidget);
    expect(find.text('second'), findsOneWidget);

    final id = c.scheduledMessages.first.id;
    await tester.tap(find.byKey(Key('scheduled-delete-$id')));
    await tester.pumpAndSettle();
    expect(find.text('first'), findsNothing);
    expect(find.text('second'), findsOneWidget);

    await tester.tap(
      find.byKey(Key('scheduled-delete-${c.scheduledMessages.single.id}')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scheduled-empty')), findsOneWidget);
    c.dispose();
  });

  testWidgets('long-press on a chat: pin, and mute for 8 hours', (
    tester,
  ) async {
    final g = FakeChatGateway()..chats = [summary(1, title: 'Ann')];
    final c = ChatListController(g);
    await c.start();
    await tester.pumpWidget(
      host(ChatListView(controller: c, gateway: g, onOpen: (_) {})),
    );
    await tester.pump();

    await tester.longPress(find.text('Ann'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chat-action-pin')));
    await tester.pumpAndSettle();
    expect(g.pinCalls, [(1, true)]);

    await tester.longPress(find.text('Ann'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chat-action-mute-8h')));
    await tester.pumpAndSettle();
    expect(g.muteCalls, [(1, const Duration(hours: 8))]);
    c.dispose();
  });

  testWidgets('a muted chat offers Unmute; a refusal shows a message', (
    tester,
  ) async {
    final g = FakeChatGateway()
      ..chats = [summary(1, title: 'Ann', muted: true)]
      ..failAction = true;
    final c = ChatListController(g);
    await c.start();
    await tester.pumpWidget(
      host(ChatListView(controller: c, gateway: g, onOpen: (_) {})),
    );
    await tester.pump();

    await tester.longPress(find.text('Ann'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-action-mute-8h')), findsNothing);
    await tester.tap(find.byKey(const Key('chat-action-unmute')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not change this chat'), findsOneWidget);
    c.dispose();
  });
}
