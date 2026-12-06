import 'package:cloudora/features/files/files_controller.dart';
import 'package:cloudora/features/files/folder_rules_page.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/files_fixture.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('add a rule, apply it, remove it', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fx = FilesFixture();
    final c = FilesController(services: fx.services, picker: fx.picker);
    addTearDown(() async {
      c.dispose();
      await fx.dispose();
    });
    final file = (await tester.runAsync(
      () => fx.h.addFile('a.pdf', message: 1),
    ))!;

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
                  builder: (_) => FolderRulesPage(controller: c),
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
    expect(find.byKey(const Key('rules-empty')), findsOneWidget);

    await tester.tap(find.byKey(const Key('rules-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('rule-value')), 'pdf');
    await tester.enterText(find.byKey(const Key('rule-folder')), 'Docs/PDF');
    await tester.tap(find.byKey(const Key('rule-save')));
    await tester.pumpAndSettle();
    await _settle(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rule-0')), findsOneWidget);
    expect(find.text('Docs / PDF'), findsOneWidget);

    await tester.tap(find.byKey(const Key('rules-apply')));
    await tester.pump();
    await _settle(tester);
    await tester.pumpAndSettle();
    expect(find.text('Files moved: 1, failed: 0'), findsOneWidget);
    final moved = (await tester.runAsync(() => fx.h.files.get(file.id)))!;
    expect(moved.folderId, isNotNull);

    await tester.tap(find.byKey(const Key('rule-remove-0')));
    await tester.pump();
    await _settle(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rules-empty')), findsOneWidget);
  });
}
