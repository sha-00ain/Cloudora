import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/chat_statistics_page.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

Widget host(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

void main() {
  testWidgets('shows value, previous value and growth', (tester) async {
    final g = FakeChatGateway()
      ..statRows.add(
        const StatRow(
          key: 'member_count',
          value: 120,
          previous: 100,
          growth: 20,
        ),
      );
    await tester.pumpWidget(
      host(ChatStatisticsPage(gateway: g, chat: summary(1))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Members'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
    expect(find.text('+20.0%'), findsOneWidget);
    expect(find.text('Before: 100'), findsOneWidget);
  });

  testWidgets('an empty report says statistics are unavailable', (
    tester,
  ) async {
    final g = FakeChatGateway();
    await tester.pumpWidget(
      host(ChatStatisticsPage(gateway: g, chat: summary(1))),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Statistics are not available for this chat'),
      findsOneWidget,
    );
  });
}
