import 'package:cloudora/app/cloudora_app.dart';
import 'package:cloudora/data/io/external_launcher.dart';
import 'package:cloudora/domain/auth/auth_state.dart';
import 'package:cloudora/domain/feedback/feedback_models.dart';
import 'package:cloudora/domain/links/remote_links.dart';
import 'package:cloudora/features/feedback/feedback_page.dart';
import 'package:cloudora/features/settings/settings_store.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../domain/links_test.dart' show FakeFetcher, MemStore, doc;
import '../support/fakes.dart';
import 'profile_test.dart' show FakeProfile;

class _Store implements SettingsStore {
  Map<String, Object?> data = {};
  @override
  Future<Map<String, Object?>> load() async => data;
  @override
  Future<void> save(Map<String, Object?> values) async => data = Map.of(values);
}

class _Launcher implements ExternalLauncher {
  final opened = <Uri>[];
  bool result = true;
  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return result;
  }
}

class _Sender implements FeedbackSender {
  FeedbackOutcome outcome = FeedbackOutcome.sent;
  FeedbackReport? last;
  @override
  Future<FeedbackOutcome> send(FeedbackReport report) async {
    last = report;
    return outcome;
  }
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

Widget _app({
  required _Store store,
  _Launcher? launcher,
  LinksService? links,
  FeedbackSender? feedback,
}) => CloudoraApp(
  gateway: FakeAuthGateway(initial: const AuthAuthorized(_account)),
  profileFactory: FakeProfile.new,
  settingsStore: store,
  launcher: launcher ?? _Launcher(),
  links: links,
  feedback: feedback,
);

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('top-avatar')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('sheet-profile')));
  await tester.pumpAndSettle();

  await tester.tap(find.byKey(const Key('profile-settings')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(
    () => PackageInfo.setMockInitialValues(
      appName: 'Cloudora',
      packageName: 'com.cloudora.app',
      version: '7.8.9',
      buildNumber: '42',
      buildSignature: '',
    ),
  );

  group('welcome dialog', () {
    testWidgets('shows on a fresh install, once, and survives a restart', (
      tester,
    ) async {
      _surface(tester);
      final store = _Store();
      await tester.pumpWidget(_app(store: store));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('welcome-dialog')), findsOneWidget);
      expect(find.text('Welcome!'), findsOneWidget);
      expect(find.text('Aethryon Labs'), findsOneWidget);
      expect(find.text('Md. Shakil Hossain'), findsOneWidget);
      expect(find.text('Version 7.8.9+42'), findsOneWidget);
      expect(find.textContaining('feedback', findRichText: true), findsNothing);

      await tester.tap(find.byKey(const Key('welcome-start')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('welcome-dialog')), findsNothing);
      expect(store.data['welcomeSeen'], isTrue);

      // "Restart": a new app on the same stored preferences.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(store: store));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('welcome-dialog')), findsNothing);
    });

    testWidgets('an install with older saved settings is not welcomed again', (
      tester,
    ) async {
      _surface(tester);
      final store = _Store()..data = {'theme': 'dark'};
      await tester.pumpWidget(_app(store: store));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('welcome-dialog')), findsNothing);
    });
  });

  group('about and support', () {
    testWidgets(
      'About shows the credits and the dynamic version; buttons use central links',
      (tester) async {
        _surface(tester);
        final store = _Store()..data = {'welcomeSeen': true};
        final launcher = _Launcher();
        final fetcher = FakeFetcher()
          ..next = LinksFetchResult.ok(doc(), '"v2"');
        final links = LinksService(store: MemStore(), fetcher: fetcher);
        await tester.pumpWidget(
          _app(store: store, launcher: launcher, links: links),
        );
        await tester.pumpAndSettle();
        await _openSettings(tester);

        // Default links first.
        await tester.tap(find.byKey(const Key('support-button')));
        await tester.pumpAndSettle();
        expect(
          launcher.opened.last.toString(),
          'https://aethryon-labs.sh010.workers.dev/support/',
        );

        // A published change is used on the next tap, in every place.
        await links.refresh(force: true);
        await tester.tap(find.byKey(const Key('support-button')));
        await tester.pumpAndSettle();
        expect(launcher.opened.last.toString(), 'https://example.org/help');

        await tester.tap(find.byKey(const Key('settings-about')));
        await tester.pumpAndSettle();
        expect(find.text('Aethryon Labs'), findsOneWidget);
        expect(find.text('Md. Shakil Hossain'), findsOneWidget);
        expect(find.text('DEVELOPED BY'), findsOneWidget);
        expect(find.text('DEVELOPER'), findsOneWidget);
        expect(find.text('Version 7.8.9+42'), findsOneWidget);

        await tester.tap(find.byKey(const Key('about-get-in-touch')));
        await tester.pumpAndSettle();
        expect(launcher.opened.last.toString(), 'https://example.org/hello');
        await tester.tap(find.byKey(const Key('about-support')));
        await tester.pumpAndSettle();
        expect(launcher.opened.last.toString(), 'https://example.org/help');
      },
    );

    testWidgets(
      'the Support button sits in the corner without covering the profile',
      (tester) async {
        _surface(tester);
        final store = _Store()..data = {'welcomeSeen': true};
        await tester.pumpWidget(_app(store: store));
        await tester.pumpAndSettle();
        await _openSettings(tester);
        final button = tester.getRect(find.byKey(const Key('support-button')));
        final name = tester.getRect(find.byKey(const Key('settings-name')));
        expect(button.overlaps(name), isFalse);
        expect(button.right, greaterThan(500));
        expect(button.top, lessThan(200));
      },
    );

    testWidgets('a failed browser launch shows a message and does not crash', (
      tester,
    ) async {
      _surface(tester);
      final store = _Store()..data = {'welcomeSeen': true};
      final launcher = _Launcher()..result = false;
      await tester.pumpWidget(_app(store: store, launcher: launcher));
      await tester.pumpAndSettle();
      await _openSettings(tester);
      await tester.tap(find.byKey(const Key('support-button')));
      await tester.pumpAndSettle();
      expect(find.text('Could not open the link.'), findsOneWidget);
    });
  });

  group('feedback', () {
    Future<void> openPage(WidgetTester tester, _Sender sender) async {
      _surface(tester);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: FeedbackPage(sender: sender),
        ),
      );
    }

    testWidgets('sends, thanks and clears; keeps the text on failure', (
      tester,
    ) async {
      final sender = _Sender();
      await openPage(tester, sender);
      await tester.enterText(
        find.byKey(const Key('feedback-message')),
        'Great app',
      );
      await tester.tap(find.byKey(const Key('feedback-cat-idea')));
      await tester.pump();
      sender.outcome = FeedbackOutcome.failed;
      await tester.tap(find.byKey(const Key('feedback-send')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('feedback-note')), findsOneWidget);
      expect(find.text('Great app'), findsOneWidget);

      sender.outcome = FeedbackOutcome.sent;
      await tester.tap(find.byKey(const Key('feedback-send')));
      await tester.pumpAndSettle();
      expect(find.text('Thank you! Your feedback was sent.'), findsOneWidget);
      expect(find.text('Great app'), findsNothing);
      expect(sender.last!.category, FeedbackCategory.idea);
      expect(sender.last!.appVersion, '7.8.9+42');
    });

    testWidgets('too-short text is not sent', (tester) async {
      final sender = _Sender();
      await openPage(tester, sender);
      await tester.enterText(find.byKey(const Key('feedback-message')), 'hi');
      await tester.tap(find.byKey(const Key('feedback-send')));
      await tester.pumpAndSettle();
      expect(sender.last, isNull);
      expect(find.text('Please write at least 3 characters.'), findsOneWidget);
    });
  });
}
