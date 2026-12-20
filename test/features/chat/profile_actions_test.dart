import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/contact_info_page.dart';
import 'package:cloudora/features/chat/formatted_text.dart';
import 'package:cloudora/features/chat/new_chat_pages.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

Widget host(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

ContactProfile profile({bool isContact = false}) =>
    ContactProfile(userId: 5, name: 'Ann Lee', isContact: isContact);

void main() {
  group('contact page actions', () {
    testWidgets('add to contacts asks for a name and saves it', (tester) async {
      tall(tester);
      final g = FakeChatGateway()..contactValue = profile();
      await tester.pumpWidget(
        host(ContactInfoPage(gateway: g, chat: summary(1, userId: 5))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('contact-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('contact-first')), 'Ann');
      await tester.enterText(find.byKey(const Key('contact-last')), '');
      await tester.tap(find.byKey(const Key('contact-name-save')));
      await tester.pumpAndSettle();
      expect(g.addedContacts, [(5, 'Ann', '')]);
    });

    testWidgets('delete contact asks first', (tester) async {
      tall(tester);
      final g = FakeChatGateway()..contactValue = profile(isContact: true);
      await tester.pumpWidget(
        host(ContactInfoPage(gateway: g, chat: summary(1, userId: 5))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('contact-remove')));
      await tester.pumpAndSettle();
      expect(g.removedContacts, isEmpty);
      await tester.tap(find.byKey(const Key('confirm-ok')));
      await tester.pumpAndSettle();
      expect(g.removedContacts, [5]);
    });

    testWidgets('delete chat asks first and then deletes', (tester) async {
      tall(tester);
      final g = FakeChatGateway()..contactValue = profile();
      await tester.pumpWidget(
        host(ContactInfoPage(gateway: g, chat: summary(1, userId: 5))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('contact-delete-chat')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-cancel')));
      await tester.pumpAndSettle();
      expect(g.deletedChats, isEmpty);
      await tester.tap(find.byKey(const Key('contact-delete-chat')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-ok')));
      await tester.pumpAndSettle();
      expect(g.deletedChats, [1]);
    });

    testWidgets('mute offers durations', (tester) async {
      tall(tester);
      final g = FakeChatGateway()..contactValue = profile();
      await tester.pumpWidget(
        host(ContactInfoPage(gateway: g, chat: summary(1, userId: 5))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('contact-mute')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mute-choice-8h')));
      await tester.pumpAndSettle();
      expect(g.muteCalls.last, (1, const Duration(hours: 8)));
    });
  });

  group('new group', () {
    testWidgets('pick people, name it, create', (tester) async {
      tall(tester);
      final g = FakeChatGateway()
        ..contactList = const [
          ContactSummary(userId: 5, name: 'Ann'),
          ContactSummary(userId: 6, name: 'Bob'),
        ];
      ChatSummary? made;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => made = await newGroupFlow(context, g),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('picker-6')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('picker-done')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('new-text')), 'Team');
      await tester.tap(find.byKey(const Key('new-text-ok')));
      await tester.pumpAndSettle();
      expect(g.createdGroups.single.$1, 'Team');
      expect(g.createdGroups.single.$2, [6]);
      expect(made?.id, 77);
    });
  });

  group('entityTarget', () {
    test('links, mentions, mail and phones', () {
      const text = 'see example.com @ann mail a@b.c +880 17';
      expect(
        entityTarget(
          const TextEntity(kind: EntityKind.url, offset: 4, length: 11),
          text,
        ),
        Uri.parse('https://example.com'),
      );
      expect(
        entityTarget(
          const TextEntity(kind: EntityKind.mention, offset: 16, length: 4),
          text,
        ),
        Uri.parse('https://t.me/ann'),
      );
      expect(
        entityTarget(
          const TextEntity(
            kind: EntityKind.textUrl,
            offset: 0,
            length: 3,
            url: 'https://x.org',
          ),
          text,
        ),
        Uri.parse('https://x.org'),
      );
      expect(
        entityTarget(
          const TextEntity(kind: EntityKind.bold, offset: 0, length: 3),
          text,
        ),
        isNull,
      );
    });
  });
}
