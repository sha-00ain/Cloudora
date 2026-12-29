import 'package:cloudora/domain/connectivity/connection_monitor.dart';
import 'package:cloudora/domain/index/file_query.dart';
import 'package:cloudora/domain/index/index_models.dart';
import 'package:cloudora/features/files/files_controller.dart';
import 'package:cloudora/features/files/files_page.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/files_fixture.dart';
import '../support/index_harness.dart';

Widget _host(FilesController c) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: FilesPage(controller: c)),
);

void _surface(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Lets the controller's real async work (SQLite, futures) finish, then
/// rebuilds the widgets.
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
  await tester.pump();
}

final _dialogField = find.descendant(
  of: find.byType(AlertDialog),
  matching: find.byType(TextField),
);

Future<void> _newFolderDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('more-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('New folder'));
  await tester.pumpAndSettle();
}

void main() {
  late FilesFixture fx;
  late FilesController c;

  Future<void> open(
    WidgetTester tester, {
    int? chat = IndexHarness.chatId,
  }) async {
    _surface(tester);
    fx = FilesFixture(chat: chat);
    c = FilesController(services: fx.services, picker: fx.picker);
    addTearDown(() async {
      c.dispose();
      await fx.dispose();
    });
    await tester.pumpWidget(_host(c));
    await tester.runAsync(c.start);
    await _settle(tester);
  }

  testWidgets('first run: explains the channel and creates it on request', (
    tester,
  ) async {
    await open(tester, chat: null);
    expect(find.text('Set up your Cloudora storage'), findsOneWidget);
    expect(find.textContaining('private Telegram channel'), findsOneWidget);
    expect(
      fx.remote.createCalls,
      0,
      reason: 'nothing is created automatically',
    );

    await tester.tap(find.text('Create private channel'));
    await _settle(tester);

    expect(fx.remote.createCalls, 1);
    expect(find.text('This folder is empty'), findsOneWidget);
  });

  testWidgets('shows folders and files; folders can be created and opened', (
    tester,
  ) async {
    await open(tester);
    await fx.h.addFile('report.pdf', message: 1, size: 2048);
    await tester.runAsync(() => c.openFolder(null));
    await tester.pump();

    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.text('2 KB'), findsOneWidget);

    await _newFolderDialog(tester);
    await tester.enterText(_dialogField, 'Invoices');
    await tester.tap(find.text('Save'));
    await _settle(tester);
    await tester.pumpAndSettle(); // let the dialog finish closing
    expect(find.text('Invoices'), findsOneWidget);

    await tester.tap(find.text('Invoices'));
    await _settle(tester);
    expect(find.textContaining('All files / Invoices'), findsOneWidget);
    expect(find.text('This folder is empty'), findsOneWidget);
    expect(find.byTooltip('Up one level'), findsOneWidget);
  });

  testWidgets('a duplicate folder name shows a message', (tester) async {
    await open(tester);
    await fx.h.folders.create(name: 'Docs');
    await tester.runAsync(() => c.openFolder(null));
    await tester.pump();

    await _newFolderDialog(tester);
    await tester.enterText(_dialogField, 'docs');
    await tester.tap(find.text('Save'));
    await _settle(tester);
    expect(
      find.text('An item with that name already exists here.'),
      findsOneWidget,
    );
  });

  testWidgets('files missing on Telegram are marked, not hidden', (
    tester,
  ) async {
    await open(tester);
    final f = await fx.h.addFile('old.zip', message: 2);
    await fx.h.files.setState(f.id, FileState.missing);
    await tester.runAsync(() => c.openFolder(null));
    await tester.pump();
    expect(find.text('old.zip'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'old.zip'),
        matching: find.text('Missing on Telegram'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('upload appears in the transfers sheet', (tester) async {
    await open(tester);
    fx.fs.files['/in/a.bin'] = 4096;
    fx.picker.next = ['/in/a.bin'];

    await tester.tap(find.text('Upload'));
    await _settle(tester);
    expect(find.text('Upload started.'), findsOneWidget);

    await tester.tap(find.byTooltip('Transfers'));
    await tester.pumpAndSettle();
    expect(find.text('a.bin'), findsOneWidget);
    expect(find.textContaining('In progress'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('wide layout shows the collections panel; filter by search', (
    tester,
  ) async {
    await open(tester);
    await fx.h.addFile('alpha.txt');
    await fx.h.addFile('beta.txt');
    await tester.runAsync(() => c.openFolder(null));
    await tester.pump();

    // The panel sits behind the ☰ button: closed first, one tap opens it,
    // another closes it.
    expect(find.widgetWithText(ListTile, 'Starred'), findsNothing);
    await tester.tap(find.byKey(const Key('collections-toggle')));
    await _settle(tester);
    expect(find.widgetWithText(ListTile, 'Starred'), findsOneWidget);
    await tester.tap(find.byKey(const Key('collections-toggle')));
    await _settle(tester);
    expect(find.widgetWithText(ListTile, 'Starred'), findsNothing);

    await tester.enterText(find.byKey(const Key('files-search')), 'alp');
    await _settle(tester);
    expect(find.text('alpha.txt'), findsOneWidget);
    expect(find.text('beta.txt'), findsNothing);
  });

  testWidgets('star a file, then find it in Starred', (tester) async {
    await open(tester);
    await fx.h.addFile('alpha.txt');
    await fx.h.addFile('beta.txt');
    await tester.runAsync(() => c.openFolder(null));
    await tester.pump();

    await tester.tap(find.byTooltip('Star').first);
    await _settle(tester);
    await tester.tap(find.byKey(const Key('collections-toggle')));
    await _settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Starred'));
    await _settle(tester);
    expect(find.text('alpha.txt'), findsOneWidget);
    expect(find.text('beta.txt'), findsNothing);
  });

  testWidgets('long press selects; trash moves to Trash with a hint', (
    tester,
  ) async {
    await open(tester);
    await fx.h.addFile('alpha.txt');
    await tester.runAsync(() => c.openFolder(null));
    await tester.pump();

    await tester.longPress(find.text('alpha.txt'));
    await tester.pump();
    expect(find.text('1 selected'), findsOneWidget);

    await tester.tap(find.byTooltip('Move to trash'));
    await _settle(tester);
    expect(find.text('alpha.txt'), findsNothing);

    await tester.tap(find.byKey(const Key('collections-toggle')));
    await _settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Trash'));
    await _settle(tester);
    expect(find.text('alpha.txt'), findsOneWidget);
    expect(find.textContaining('still on Telegram'), findsOneWidget);
  });

  testWidgets('permanent delete asks for confirmation first', (tester) async {
    await open(tester);
    final f = await fx.h.addFile('alpha.txt', message: 21);
    await fx.h.files.trash(f.id);
    await tester.runAsync(() => c.showCollection(SmartCollection.trash));
    await tester.pump();

    await tester.longPress(find.text('alpha.txt'));
    await tester.pump();
    await tester.tap(find.byTooltip('Delete forever'));
    await tester.pumpAndSettle();
    expect(find.text('Delete from Telegram?'), findsOneWidget);
    expect(fx.deleter.calls, isEmpty);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fx.deleter.calls, isEmpty);

    await tester.tap(find.byTooltip('Delete forever'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete forever'));
    await _settle(tester);
    expect(fx.deleter.calls.single.$2, [21]);
  });

  testWidgets('narrow layout uses chips instead of a side panel', (
    tester,
  ) async {
    _surface(tester);
    tester.view.physicalSize = const Size(400, 900);
    fx = FilesFixture();
    c = FilesController(services: fx.services, picker: fx.picker);
    addTearDown(() async {
      c.dispose();
      await fx.dispose();
    });
    await tester.pumpWidget(_host(c));
    await tester.runAsync(c.start);
    await _settle(tester);
    expect(find.byType(ChoiceChip), findsWidgets);
    expect(find.widgetWithText(ListTile, 'Starred'), findsNothing);
  });

  testWidgets('offline shows a banner with the saved list; online hides it', (
    tester,
  ) async {
    await open(tester);
    await fx.h.addFile('saved.txt');
    await tester.runAsync(() => c.openFolder(null));
    await tester.pump();

    fx.connection.set(ConnectionStatus.offline);
    await _settle(tester);
    expect(find.textContaining("You're offline"), findsOneWidget);
    expect(find.text('saved.txt'), findsOneWidget);

    fx.connection.set(ConnectionStatus.online);
    await _settle(tester);
    expect(find.textContaining("You're offline"), findsNothing);
  });

  testWidgets('a failed refresh shows a banner with Try again', (tester) async {
    await open(tester);
    fx.remote.listError = StateError('net');
    await tester.runAsync(() => c.refresh());
    await tester.pump();
    expect(find.textContaining("Couldn't reach Telegram"), findsOneWidget);

    fx.remote.listError = null;
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(find.textContaining("Couldn't reach Telegram"), findsNothing);
  });

  testWidgets('a load failure shows the error state, retry recovers', (
    tester,
  ) async {
    _surface(tester);
    fx = FilesFixture();
    fx.remote.chatError = StateError('db');
    c = FilesController(services: fx.services, picker: fx.picker);
    addTearDown(() async {
      c.dispose();
      await fx.dispose();
    });
    await tester.pumpWidget(_host(c));
    await tester.runAsync(c.start);
    await _settle(tester);
    expect(find.text("Couldn't open your files"), findsOneWidget);

    fx.remote.chatError = null;
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(find.text('This folder is empty'), findsOneWidget);
  });

  testWidgets(
    'keyboard: Ctrl+F focuses search, Esc clears selection, F1 lists shortcuts',
    (tester) async {
      await open(tester);
      await fx.h.addFile('alpha.txt');
      await tester.runAsync(() => c.openFolder(null));
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      final field = tester.widget<TextField>(
        find.byKey(const Key('files-search')),
      );
      expect(field.focusNode!.hasFocus, isTrue);

      c.toggleSelected(c.files.single.id);
      await tester.pump();
      field.focusNode!.unfocus(
        disposition: UnfocusDisposition.previouslyFocusedChild,
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(c.selecting, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      expect(find.text('Keyboard shortcuts'), findsOneWidget);
      expect(find.text('Ctrl+F'), findsOneWidget);
    },
  );

  testWidgets('Delete key trashes the selection', (tester) async {
    await open(tester);
    await fx.h.addFile('alpha.txt');
    await tester.runAsync(() => c.openFolder(null));
    await tester.pump();
    c.toggleSelected(c.files.single.id);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await _settle(tester);
    expect(find.text('alpha.txt'), findsNothing);
  });

  testWidgets('storage and cache dialog shows size and clears', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('more-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Storage and cache'));
    await _settle(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('3 file(s)'), findsOneWidget);

    await tester.tap(find.text('Clear cache'));
    await _settle(tester);
    await tester.pumpAndSettle();
    expect(fx.cache.clearCalls, 1);
    expect(find.textContaining('0 file(s)'), findsOneWidget);
  });
}
