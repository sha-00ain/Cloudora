import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/features/files/drive_tools_pages.dart';
import 'package:cloudora/features/files/files_controller.dart';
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

  Future<void> open(
    WidgetTester tester,
    Widget Function(List<FileRecord> all) page,
  ) async {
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
    await tester.runAsync(() async {
      await fx.h.addFile('a.txt', message: 1, size: 100);
      final sub = await fx.h.folders.create(name: 'Copies');
      await fx.h.addFile('a.txt', message: 2, size: 100, folderId: sub.id);
      await fx.h.addFile('b.jpg', message: 3, size: 500);
    });
    final all = List<FileRecord>.of((await tester.runAsync(c.allRecords))!)
      ..sort((a, b) => a.remote.messageId.compareTo(b.remote.messageId));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              key: const Key('go'),
              onPressed: () => Navigator.of(
                context,
              ).push<void>(MaterialPageRoute(builder: (_) => page(all))),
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

  testWidgets('storage analytics shows totals and the biggest file', (
    tester,
  ) async {
    await open(tester, (_) => StorageAnalyticsPage(controller: c));
    expect(find.byKey(const Key('analytics-total')), findsOneWidget);
    expect(find.textContaining('3 files'), findsWidgets);
    expect(find.text('b.jpg'), findsWidgets);
  });

  testWidgets(
    'duplicates: lists the group and trashes the extra after confirm',
    (tester) async {
      await open(tester, (_) => DuplicatesPage(controller: c));
      expect(find.byKey(const Key('dup-summary')), findsOneWidget);
      await tester.tap(find.byKey(const Key('dup-trash-all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dup-confirm')));
      await tester.pumpAndSettle();
      await _settle(tester);
      expect(find.byKey(const Key('dup-none')), findsOneWidget);
      final all = await tester.runAsync(c.allRecords);
      expect(all!.where((f) => f.isTrashed), hasLength(1));
    },
  );

  testWidgets('bulk rename: preview, conflict blocks apply, then renames', (
    tester,
  ) async {
    await open(tester, (all) => BulkRenamePage(controller: c, files: all));
    // Nothing typed yet: no change, apply disabled.
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('rename-apply')))
          .onPressed,
      isNull,
    );

    // 'b.jpg' -> 'a.txt' collides with the 'a.txt' that stays in the folder.
    await tester.enterText(find.byKey(const Key('rename-find')), 'b.jpg');
    await tester.enterText(find.byKey(const Key('rename-with')), 'a.txt');
    await tester.pump();
    expect(find.text('Name already used'), findsWidgets);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('rename-apply')))
          .onPressed,
      isNull,
    );

    // Numbering resolves it.
    await tester.tap(find.text('Numbering'));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('rename-base')), 'Doc');
    await tester.pump();
    expect(find.textContaining('Doc 001.txt'), findsOneWidget);
    expect(find.textContaining('Doc 003.jpg'), findsOneWidget);

    await tester.tap(find.byKey(const Key('rename-apply')));
    await tester.pump();
    await _settle(tester);
    await tester.pumpAndSettle();

    final names = (await tester.runAsync(
      c.allRecords,
    ))!.map((f) => f.name).toSet();
    expect(names, {'Doc 001.txt', 'Doc 002.txt', 'Doc 003.jpg'});
  });
}
