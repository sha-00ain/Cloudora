import 'package:cloudora/domain/index/import_sources.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/features/files/files_controller.dart';
import 'package:cloudora/features/files/import_page.dart';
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
  late FilesFixture fx;
  late FilesController c;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    fx = FilesFixture(chat: IndexHarness.chatId);
    c = FilesController(services: fx.services, picker: fx.picker);
    addTearDown(() async {
      c.dispose();
      await fx.dispose();
    });
    await tester.runAsync(c.start);
    fx.importChats
      ..found = [
        const ImportSource(
          chatId: -500,
          title: 'News',
          kind: ImportKind.channel,
        ),
        const ImportSource(
          chatId: -600,
          title: 'Dev group',
          kind: ImportKind.group,
        ),
      ]
      ..listings[-500] = RemoteListing(
        chatId: -500,
        files: [remoteFile(1, name: 'a.pdf', chatId: -500)],
        complete: true,
      );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              key: const Key('go'),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => ImportPage(controller: c)),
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
  }

  testWidgets('add a chat from the list, then stop importing it', (
    tester,
  ) async {
    await open(tester);
    expect(find.byKey(const Key('import-empty')), findsOneWidget);

    await tester.tap(find.byKey(const Key('import-add')));
    await tester.pumpAndSettle();
    await _settle(tester);
    expect(find.byKey(const Key('import-pick--500')), findsOneWidget);
    expect(find.byKey(const Key('import-pick--600')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('import-search')), 'dev');
    await tester.pump();
    expect(find.byKey(const Key('import-pick--500')), findsNothing);

    await tester.enterText(find.byKey(const Key('import-search')), 'news');
    await tester.pump();
    await tester.tap(find.byKey(const Key('import-pick--500')));
    await tester.pumpAndSettle();
    await _settle(tester);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('import-source--500')), findsOneWidget);
    expect(find.text('1 new files found'), findsOneWidget);
    final all = await tester.runAsync(c.allRecords);
    expect(all!.where((f) => f.remote.chatId == -500), hasLength(1));

    await tester.tap(find.byKey(const Key('import-remove--500')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('import-remove-confirm')));
    await tester.pumpAndSettle();
    await _settle(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('import-empty')), findsOneWidget);
    final after = await tester.runAsync(c.allRecords);
    expect(after!.where((f) => f.remote.chatId == -500), isEmpty);
    expect(
      fx.deleter.calls,
      isEmpty,
      reason: 'nothing may be deleted on Telegram',
    );
  });
}
