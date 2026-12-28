import 'package:cloudora/app/cloudora_app.dart';
import 'package:cloudora/domain/auth/auth_state.dart';
import 'package:cloudora/features/gallery/collections_page.dart';
import 'package:cloudora/features/settings/settings_store.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';
import 'profile_test.dart' show FakeProfile;

class _Store implements SettingsStore {
  Map<String, Object?> data = {};
  @override
  Future<Map<String, Object?>> load() async => data;
  @override
  Future<void> save(Map<String, Object?> values) async => data = Map.of(values);
}

const _account = AccountInfo(
  displayName: 'Ada L',
  username: 'ada',
  phoneNumber: '+8801712345678',
);

void _surface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<_Store> _open(WidgetTester tester) async {
  final store = _Store();
  await tester.pumpWidget(
    CloudoraApp(
      gateway: FakeAuthGateway(initial: const AuthAuthorized(_account)),
      profileFactory: FakeProfile.new,
      settingsStore: store,
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

void main() {
  test('pinned collections: defaults, none, and a chosen list', () {
    expect(pinnedCollections(''), [
      CollectionKind.favorites,
      CollectionKind.screenshots,
      CollectionKind.trash,
    ]);
    expect(pinnedCollections('-'), isEmpty);
    expect(pinnedCollections('videos,bogus,trash'), [
      CollectionKind.videos,
      CollectionKind.trash,
    ]);
  });

  testWidgets(
    'the top bar has the plus button and the profile picture, and a floating bar with search',
    (tester) async {
      _surface(tester);
      await _open(tester);
      expect(find.byKey(const Key('top-create')), findsOneWidget);
      expect(find.byKey(const Key('top-avatar')), findsOneWidget);
      expect(find.byKey(const Key('floating-nav')), findsOneWidget);
      expect(find.byKey(const Key('nav-search')), findsOneWidget);
      expect(find.text('Photos'), findsOneWidget);
      expect(find.text('Collections'), findsOneWidget);
      expect(find.text('Drive'), findsOneWidget);
    },
  );

  testWidgets(
    'the profile picture opens the account popup with the main pages',
    (tester) async {
      _surface(tester);
      await _open(tester);
      await tester.tap(find.byKey(const Key('top-avatar')));
      await tester.pumpAndSettle();
      expect(find.text('Ada L'), findsOneWidget);
      expect(find.byKey(const Key('sheet-profile')), findsOneWidget);
      expect(find.byKey(const Key('sheet-photos-settings')), findsOneWidget);
      expect(find.byKey(const Key('sheet-settings')), findsOneWidget);
      await tester.tap(find.byKey(const Key('sheet-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sheet-profile')), findsNothing);
    },
  );

  testWidgets('Photos view saves the chosen layout and switches', (
    tester,
  ) async {
    _surface(tester);
    final store = await _open(tester);
    await tester.tap(find.byKey(const Key('top-avatar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sheet-photos-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('photos-layout-month')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('photos-show-dates')));
    await tester.pumpAndSettle();
    expect(store.data.toString(), contains('month'));
    expect(store.data.toString(), contains('photos.dates'));
  });

  testWidgets('the plus button lists what can be created', (tester) async {
    _surface(tester);
    await _open(tester);
    await tester.tap(find.byKey(const Key('top-create')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('create-upload')), findsOneWidget);
    expect(find.byKey(const Key('create-folder')), findsOneWidget);
    expect(find.byKey(const Key('create-backup-now')), findsOneWidget);
  });

  testWidgets('search says it is not available without the photo library', (
    tester,
  ) async {
    _surface(tester);
    await _open(tester);
    await tester.tap(find.byKey(const Key('nav-search')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        AppLocalizations.of(
          tester.element(find.byType(Scaffold).last),
        ).galleryNotAvailable,
      ),
      findsOneWidget,
    );
  });
}
