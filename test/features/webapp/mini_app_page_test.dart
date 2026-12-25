import 'package:cloudora/domain/chat/chat_models.dart';
import 'package:cloudora/features/webapp/mini_app_page.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_gateway.dart';

void main() {
  testWidgets('main button, back button and close follow the page', (
    tester,
  ) async {
    final g = FakeChatGateway();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MiniAppPage(
          session: const WebAppSession(
            url: 'https://example.com/app',
            launchId: 5,
            title: 'Shop',
          ),
          gateway: g,
          theme: const {'text_color': 0xFFFFFF},
        ),
      ),
    );
    final dyn = tester.state(find.byType(MiniAppPage)) as dynamic;
    expect(find.byKey(const Key('miniapp-main')), findsNothing);
    expect(find.byKey(const Key('miniapp-close')), findsOneWidget);

    await dyn.handleMessage(
      '{"type":"web_app_setup_main_button","data":"{\\"is_visible\\":true,\\"is_active\\":true,\\"text\\":\\"Pay\\"}"}',
    );
    await tester.pump();
    expect(find.text('Pay'), findsOneWidget);

    await dyn.handleMessage(
      '{"type":"web_app_setup_back_button","data":{"is_visible":true}}',
    );
    await tester.pump();
    expect(find.byKey(const Key('miniapp-back')), findsOneWidget);

    await dyn.handleMessage('not json');
    await dyn.handleMessage(
      '{"type":"web_app_setup_main_button","data":{"is_visible":false}}',
    );
    await tester.pump();
    expect(find.byKey(const Key('miniapp-main')), findsNothing);
  });

  testWidgets('closing the page tells Telegram to close the mini app', (
    tester,
  ) async {
    final g = FakeChatGateway();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MiniAppPage(
                  session: const WebAppSession(
                    url: 'https://example.com',
                    launchId: 9,
                    title: 'x',
                  ),
                  gateway: g,
                  theme: const {},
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
    await tester.tap(find.byKey(const Key('miniapp-close')));
    await tester.pumpAndSettle();
    expect(g.closedWebApps, [9]);
  });
}
