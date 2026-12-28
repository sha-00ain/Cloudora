import 'package:cloudora/domain/security/security_gateway.dart';
import 'package:cloudora/app/cloudora_app.dart';
import 'package:cloudora/domain/auth/auth_state.dart';
import 'package:cloudora/domain/security/passcode_service.dart';
import 'package:cloudora/features/security/app_lock_gate.dart';
import 'package:cloudora/features/security/blocked_users_page.dart';
import 'package:cloudora/features/security/devices_page.dart';
import 'package:cloudora/features/security/passcode_page.dart';
import 'package:cloudora/features/security/two_step_page.dart';
import 'package:cloudora/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';
import '../support/security_fakes.dart';
import 'profile_test.dart' show FakeProfile;

const _account = AccountInfo(
  displayName: 'Test User',
  username: 'testuser',
  phoneNumber: '+8801712345678',
);

void _surface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

/// Pushes [page] like the app does, so `pop` works.
Future<void> _open(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(
    _app(
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            key: const Key('open'),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => page)),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('open')));
  await tester.pumpAndSettle();
}

Future<void> _typePin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(find.byKey(Key('pin-$d')));
    await tester.pump();
  }
  await tester.tap(find.byKey(const Key('pin-ok')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Profile -> Settings shows the Telegram-style menu', (
    tester,
  ) async {
    _surface(tester);
    final security = FakeSecurity();
    await tester.pumpWidget(
      CloudoraApp(
        gateway: FakeAuthGateway(initial: const AuthAuthorized(_account)),
        profileFactory: FakeProfile.new,
        securityFactory: () => security,
        privacyFactory: null,
        passcode: PasscodeService(MemPasscodeStore(), iterations: 2),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('top-avatar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sheet-profile')));
    await tester.pumpAndSettle();
    expect(find.text('Ada L'), findsOneWidget);
    expect(find.byKey(const Key('profile-set-photo')), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-settings')));
    await tester.pumpAndSettle();
    for (final k in [
      'settings-account',
      'settings-appearance',
      'settings-privacy',
      'settings-devices',
      'settings-data',
      'settings-language',
      'settings-about',
    ]) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }
    expect(find.text('Number, Username, Bio'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-privacy')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('security-two-step')), findsOneWidget);
    expect(find.byKey(const Key('security-passcode')), findsOneWidget);
    expect(find.text('Off'), findsWidgets);
  });

  testWidgets('two-step: set, wrong old password, remove', (tester) async {
    _surface(tester);
    final g = FakeSecurity();
    await _open(tester, TwoStepPage(gateway: g));

    await tester.tap(find.byKey(const Key('two-step-set')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('two-step-new')), 'abc');
    await tester.enterText(find.byKey(const Key('two-step-repeat')), 'abd');
    await tester.tap(find.byKey(const Key('two-step-save')));
    await tester.pumpAndSettle();
    expect(find.text('The passwords do not match.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('two-step-repeat')), 'abc');
    await tester.enterText(find.byKey(const Key('two-step-hint')), 'pet');
    await tester.tap(find.byKey(const Key('two-step-save')));
    await tester.pumpAndSettle();
    expect(g.calls, ['password:set:pet']);
    expect(find.byKey(const Key('two-step-change')), findsOneWidget);
    expect(find.byKey(const Key('two-step-no-recovery')), findsOneWidget);

    // Remove with a wrong password: refused and the form stays.
    await tester.tap(find.byKey(const Key('two-step-remove')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('two-step-remove-confirm')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('two-step-old')), 'nope');
    await tester.tap(find.byKey(const Key('two-step-save')));
    await tester.pumpAndSettle();
    expect(find.text('That password is not correct.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('two-step-old')), 'abc');
    await tester.tap(find.byKey(const Key('two-step-save')));
    await tester.pumpAndSettle();
    expect(g.calls.last, 'password:removed:');
    expect(find.byKey(const Key('two-step-set')), findsOneWidget);
  });

  testWidgets('devices: end one session and all others', (tester) async {
    _surface(tester);
    final g = FakeSecurity();
    await _open(tester, DevicesPage(gateway: g));
    expect(find.text('This device'), findsOneWidget);
    expect(find.byKey(const Key('session-2')), findsOneWidget);
    expect(find.byKey(const Key('session-end-1')), findsNothing);

    await tester.tap(find.byKey(const Key('session-end-2')));
    await tester.pumpAndSettle();
    expect(g.calls, ['end:2']);
    expect(find.byKey(const Key('session-2')), findsNothing);
    expect(find.text('No other sessions.'), findsOneWidget);
  });

  testWidgets('devices: connected websites can be disconnected', (
    tester,
  ) async {
    _surface(tester);
    final g = FakeSecurity()
      ..sites = [
        ConnectedWebsite(
          id: '9',
          domain: 'example.com',
          botName: 'Login Bot',
          browser: 'Chrome',
          location: 'Dhaka',
          lastActive: DateTime(2026, 11, 7),
        ),
      ];
    await _open(tester, DevicesPage(gateway: g));
    expect(find.text('example.com'), findsOneWidget);
    await tester.tap(find.byKey(const Key('website-end-9')));
    await tester.pumpAndSettle();
    expect(g.calls, ['site-9']);
    expect(find.text('example.com'), findsNothing);
  });

  testWidgets('devices: load failure offers retry', (tester) async {
    _surface(tester);
    final g = FakeSecurity()..failSessions = true;
    await _open(tester, DevicesPage(gateway: g));
    expect(find.text('Could not load your devices.'), findsOneWidget);
    g.failSessions = false;
    await tester.tap(find.byKey(const Key('devices-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('session-1')), findsOneWidget);
  });

  testWidgets('blocked users can be unblocked', (tester) async {
    _surface(tester);
    final g = FakeSecurity();
    await _open(tester, BlockedUsersPage(gateway: g));
    expect(find.text('Spammer'), findsOneWidget);
    await tester.tap(find.byKey(const Key('unblock-5')));
    await tester.pumpAndSettle();
    expect(g.calls, ['unblock:5']);
    expect(find.text('You have not blocked anyone.'), findsOneWidget);
  });

  testWidgets('passcode: turn on, lock, wrong then right pin, turn off', (
    tester,
  ) async {
    _surface(tester);
    final svc = PasscodeService(MemPasscodeStore(), iterations: 2);
    await _open(tester, PasscodePage(service: svc));

    await tester.tap(find.byKey(const Key('passcode-on')));
    await tester.pumpAndSettle();
    await _typePin(tester, '12'); // too short
    expect(find.text('Use 4 to 8 digits.'), findsOneWidget);
    await _typePin(tester, '4321');
    await _typePin(tester, '4321');
    expect(svc.isSet, isTrue);
    expect(find.byKey(const Key('passcode-off')), findsOneWidget);

    // Lock screen in front of the app.
    // Clear the old app first: a MaterialApp of the same type would keep its
    // navigator, and with it the passcode page pushed above the new home.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _app(AppLockGate(service: svc, child: const Text('secret'))),
    );
    svc
      ..onBackground()
      ..onForeground(); // 1 minute default: not locked yet
    expect(svc.locked, isFalse);
    await svc.setAutoLock(AutoLock.immediately);
    svc
      ..onBackground()
      ..onForeground();
    expect(svc.autoLock, AutoLock.immediately);
    expect(svc.locked, isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      find.text('secret'),
      findsOneWidget,
      reason: 'the gate is on screen',
    );
    expect(
      find.byType(LockScreen),
      findsOneWidget,
      reason: 'locked, so covered',
    );
    expect(find.byKey(const Key('lock-screen')), findsOneWidget);

    await _typePin(tester, '0000');
    expect(find.byKey(const Key('lock-message')), findsOneWidget);
    await _typePin(tester, '4321');
    expect(find.byKey(const Key('lock-screen')), findsNothing);
  });
}
