import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/features/files/files_controller.dart';
import 'package:cloudora/features/files/integrity_page.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/files_fixture.dart';
import '../support/index_harness.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets(
    'check now finds a missing file; removing it clears the problem',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fx = FilesFixture(chat: IndexHarness.chatId);
      final c = FilesController(services: fx.services, picker: fx.picker);
      addTearDown(() async {
        c.dispose();
        await fx.dispose();
      });
      await tester.runAsync(() async {
        for (var m = 1; m <= 3; m++) {
          await fx.h.addFile('f$m.txt', message: m);
        }
      });
      RemoteListing listingOf(List<int> messages) => RemoteListing(
        chatId: IndexHarness.chatId,
        files: [for (final m in messages) remoteFile(m, name: 'f$m.txt')],
        complete: true,
      );
      // Start-up refreshes once: Telegram has all three.
      fx.remote.listing = listingOf([1, 2, 3]);
      await tester.runAsync(c.start);
      await _settle(tester);
      // Then message 3 disappears from Telegram.
      fx.remote.listing = listingOf([1, 2]);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                key: const Key('go'),
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => IntegrityPage(controller: c),
                  ),
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('go')));
      await tester.pumpAndSettle();
      await _settle(tester);
      expect(find.text('No problems found in 3 files.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('integrity-check')));
      await tester.pump();
      await _settle(tester);
      await tester.pumpAndSettle();
      expect(find.text('1 problems in 3 files'), findsOneWidget);

      await tester.tap(find.byKey(const Key('integrity-forget')));
      await tester.pump();
      await _settle(tester);
      await tester.pumpAndSettle();
      expect(find.text('No problems found in 2 files.'), findsOneWidget);
      expect(fx.deleter.calls, isEmpty);
    },
  );
}
