import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/chat/contact_info_page.dart';
import 'package:cloudora/features/chat/shared_media_page.dart';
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
  testWidgets('links tab lists link messages, other tabs load on demand', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final g = FakeChatGateway()
      ..pages = [message(1, text: 'https://example.com')];
    await tester.pumpWidget(
      host(SharedMediaPage(gateway: g, chat: summary(1))),
    );
    await tester.pumpAndSettle();
    expect(g.searchFilters, contains(MessageFilter.photos));
    await tester.tap(find.byKey(const Key('shared-tab-links')));
    await tester.pumpAndSettle();
    expect(g.searchFilters, contains(MessageFilter.links));
    expect(find.text('https://example.com'), findsOneWidget);
  });

  testWidgets('contact page opens shared media', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final g = FakeChatGateway();
    await tester.pumpWidget(
      host(ContactInfoPage(gateway: g, chat: summary(1, userId: 5))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact-shared-media')));
    await tester.pumpAndSettle();
    expect(find.byType(SharedMediaPage), findsOneWidget);
  });
}
