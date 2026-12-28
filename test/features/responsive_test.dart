import 'package:cloudora/domain/index/file_query.dart';
import 'package:cloudora/features/files/files_controller.dart';
import 'package:cloudora/features/files/files_page.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/files_fixture.dart';

/// Window sizes from a small phone to a wide desktop window, around the 840 px
/// layout switch, each also with 200 % text.
const _sizes = <(String, Size)>[
  ('small phone', Size(320, 568)),
  ('phone', Size(412, 915)),
  ('just below the breakpoint', Size(839, 700)),
  ('at the breakpoint', Size(840, 700)),
  ('desktop', Size(1280, 800)),
  ('narrow desktop window', Size(600, 500)),
];

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
  await tester.pump();
}

Widget _host(Widget child) => MaterialApp(
  theme: ThemeData(useMaterial3: true),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('en'),
  home: Scaffold(body: child),
);

void _noError(WidgetTester tester) {
  final e = tester.takeException();
  expect(e, isNull, reason: e is FlutterError ? e.toStringDeep() : '$e');
}

void main() {
  for (final (name, size) in _sizes) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('Files page: $name, text x$scale lays out without overflow', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final fx = FilesFixture();
        final c = FilesController(services: fx.services, picker: fx.picker);
        addTearDown(() async {
          c.dispose();
          await fx.dispose();
        });
        final d = await fx.h.folders.create(
          name: 'A folder with a rather long name',
        );
        await fx.h.addFile(
          'a-really-long-file-name-that-keeps-going-and-going.tar.gz',
          size: 123456789,
        );
        await fx.h.addFile('short.txt', folderId: d.id);
        await tester.pumpWidget(_host(FilesPage(controller: c)));
        await tester.runAsync(c.start);
        await _settle(tester);
        _noError(tester);

        // Grid view, selection bar and the Trash view too.
        c.toggleGrid();
        await tester.pump();
        _noError(tester);
        c.toggleGrid();
        c.toggleSelected(c.files.first.id);
        await tester.pump();
        _noError(tester);
        c.clearSelection();
        await tester.runAsync(() => c.showCollection(SmartCollection.trash));
        await tester.pump();
        _noError(tester);
      });
    }
  }
}
