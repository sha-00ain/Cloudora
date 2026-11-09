import 'package:cloudora/domain/index/file_query.dart';
import 'package:cloudora/features/files/drive_home.dart';
import 'package:cloudora/features/files/files_controller.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/files_fixture.dart';
import '../support/transfer_fakes.dart';

void main() {
  late FilesFixture fx;
  late FilesController c;

  setUp(() {
    fx = FilesFixture();
    c = FilesController(
      services: fx.services,
      picker: fx.picker,
      homeEnabled: true,
    );
  });
  tearDown(() async {
    c.dispose();
    await fx.dispose();
  });

  Future<void> startReady() async {
    await c.start();
    await eventually(() => c.status == FilesStatus.ready && !c.refreshing);
    c.takeNotice();
  }

  test('starts on the home screen with counts per category', () async {
    await fx.h.addFile('a.jpg', mime: 'image/jpeg', size: 100);
    await fx.h.addFile('b.mp4', mime: 'video/mp4', size: 300);
    await fx.h.addFile('c.pdf', size: 50);
    await startReady();
    expect(c.showingHome, isTrue);
    expect(c.overview.totalFiles, 3);
    expect(c.overview.totalBytes, 450);
    expect(c.overview.countOf(SmartCollection.images), 1);
    expect(c.overview.countOf(SmartCollection.videos), 1);
    expect(c.overview.countOf(SmartCollection.documents), 1);
  });

  test('a category, All files and Home switch the view', () async {
    await startReady();
    await c.showCollection(SmartCollection.images);
    expect(c.showingHome, isFalse);
    await c.goHome();
    expect(c.showingHome, isTrue);
    await c.openFolder(null);
    expect(c.showingHome, isFalse);
    expect(c.inFolderView, isTrue);
  });

  test('without homeEnabled the root is a plain file list', () async {
    final plain = FilesController(services: fx.services, picker: fx.picker);
    await plain.start();
    await eventually(() => plain.status == FilesStatus.ready);
    expect(plain.showingHome, isFalse);
    plain.dispose();
  });

  test('uploadPathsToFolder creates the folder and queues the file', () async {
    await startReady();
    fx.fs.files['/in/a.bin'] = 10;
    await c.uploadPathsToFolder(['/in/a.bin'], const ['From chat']);
    await fx.backend.waitForUploads(1);
    final folders = await fx.services.folders.all();
    expect(folders.map((f) => f.name), contains('From chat'));
    expect(fx.backend.uploadRequests.single.path, '/in/a.bin');
  });

  testWidgets('home shows categories; tapping one opens it', (tester) async {
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(startReady);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DriveHome(controller: c, onOpenFile: (_) {}),
        ),
      ),
    );
    expect(find.text('Categories'), findsOneWidget);
    expect(find.text('Recent'), findsOneWidget);
    expect(find.text('Images'), findsOneWidget);
    await tester.tap(find.text('Images'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    expect(c.collection, SmartCollection.images);
  });
}
