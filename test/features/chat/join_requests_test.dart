import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/join_requests_page.dart';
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
  testWidgets('approving and declining removes the request', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final g = FakeChatGateway()
      ..joinRequestList.addAll([
        JoinRequest(userId: 7, name: 'Ana', bio: 'hi', date: DateTime(2026)),
        JoinRequest(userId: 8, name: 'Bo', bio: '', date: DateTime(2026)),
      ]);
    await tester.pumpWidget(
      host(JoinRequestsPage(gateway: g, chat: summary(1))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ana'), findsOneWidget);
    await tester.tap(find.byKey(const Key('join-yes-7')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('join-no-8')));
    await tester.pumpAndSettle();
    expect(g.processedJoin, [(7, true), (8, false)]);
    expect(find.text('Ana'), findsNothing);
    expect(find.text('No one is waiting to join'), findsOneWidget);
  });
}
