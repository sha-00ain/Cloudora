import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/contacts_page.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

void main() {
  testWidgets('lists contacts and filters them by search', (tester) async {
    final g = FakeChatGateway()
      ..contactList = const [
        ContactSummary(userId: 1, name: 'Ann Lee', username: 'ann'),
        ContactSummary(userId: 2, name: 'Bob Roy', phone: '+8801700000000'),
      ];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: ContactsPage(gateway: g)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ann Lee'), findsOneWidget);
    expect(find.text('Bob Roy'), findsOneWidget);
    expect(find.text('@ann'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'bob');
    await tester.pumpAndSettle();
    expect(find.text('Ann Lee'), findsNothing);
    expect(find.text('Bob Roy'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No contacts found.'), findsOneWidget);
  });
}
