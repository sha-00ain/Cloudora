import 'package:cloudora/app/cloudora_app.dart';
import 'package:cloudora/domain/auth/auth_gateway.dart';
import 'package:cloudora/domain/auth/auth_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

const _account = AccountInfo(
  displayName: 'Test User',
  username: 'testuser',
  phoneNumber: '+8801712345678',
);

const _codeState = AuthWaitingForCode(
  phoneNumber: '8801712345678',
  delivery: CodeDelivery.telegramApp,
  codeLength: 5,
  canResend: false,
);

void _surface(WidgetTester tester, {double width = 800, double height = 1400}) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _pumpApp(WidgetTester tester, FakeAuthGateway gateway) async {
  await tester.pumpWidget(CloudoraApp(gateway: gateway));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows loading while the client starts', (tester) async {
    _surface(tester);
    final gateway = FakeAuthGateway(initial: const AuthInitializing());
    await tester.pumpWidget(CloudoraApp(gateway: gateway));
    await tester.pump();
    expect(find.text('Starting…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('welcome screen has branding, disclosure and a connect action', (
    tester,
  ) async {
    _surface(tester);
    await _pumpApp(tester, FakeAuthGateway());
    expect(find.text('Cloudora'), findsWidgets);
    expect(find.text('Your files. Your space.'), findsOneWidget);
    expect(find.text('Independent app'), findsOneWidget);
    expect(find.text('Connect Telegram'), findsOneWidget);
    // No fake files or storage figures anywhere.
    expect(find.textContaining('GB'), findsNothing);
  });

  testWidgets('full flow: phone, code, two-step password, home, sign out', (
    tester,
  ) async {
    _surface(tester);
    final gateway = FakeAuthGateway();
    gateway.onSuccess = (call, arg) {
      switch (call) {
        case 'phone':
          gateway.emit(_codeState);
        case 'code':
          gateway.emit(const AuthWaitingForPassword(hint: 'pet name'));
        case 'password':
          gateway.emit(const AuthAuthorized(_account));
        case 'logout':
          gateway.emit(const AuthWaitingForPhone());
      }
    };
    await _pumpApp(tester, gateway);

    await tester.tap(find.text('Connect Telegram'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your phone number'), findsOneWidget);

    // Local validation catches an empty form without contacting Telegram.
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a country code.'), findsOneWidget);
    expect(gateway.calls.where((c) => c == 'phone'), isEmpty);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '880');
    await tester.enterText(fields.at(1), '1712345678');
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(gateway.calls, contains('phone'));

    expect(find.text('Enter the login code'), findsOneWidget);
    expect(find.textContaining('+8801712345678'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '12345');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();

    expect(find.text('Two-step verification'), findsOneWidget);
    expect(find.text('Hint: pet name'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'secret-pass');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Authenticated home: real account info, honest "files planned" state.
    expect(find.text('Test User'), findsOneWidget);
    expect(find.text('@testuser'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('Files are not available yet'), findsOneWidget);
    expect(find.text('Planned'), findsOneWidget);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out of Cloudora?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pumpAndSettle();

    expect(gateway.calls, contains('logout'));
    expect(find.text('Connect Telegram'), findsOneWidget);
    expect(
      find.text('Signed out. The session was ended on Telegram.'),
      findsOneWidget,
    );
  });

  testWidgets('offline sign-out explains the remaining remote session', (
    tester,
  ) async {
    _surface(tester);
    final gateway = FakeAuthGateway(initial: const AuthAuthorized(_account))
      ..logoutResult = LogoutResult.localDeletedRemoteUnconfirmed;
    gateway.onSuccess = (call, _) {
      if (call == 'logout') gateway.emit(const AuthWaitingForPhone());
    };
    await _pumpApp(tester, gateway);

    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pumpAndSettle();

    expect(find.textContaining('may still be listed'), findsOneWidget);
  });

  testWidgets('wrong code shows a friendly message and stays on the step', (
    tester,
  ) async {
    _surface(tester);
    final gateway = FakeAuthGateway(initial: _codeState)
      ..failNext = const AuthFailure(AuthFailureKind.invalidCode);
    await _pumpApp(tester, gateway);

    await tester.enterText(find.byType(TextField), '99999');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();

    expect(
      find.text('That code is not correct. Check it and try again.'),
      findsOneWidget,
    );
    expect(find.text('Enter the login code'), findsOneWidget);
  });

  testWidgets('malformed code is rejected locally', (tester) async {
    _surface(tester);
    final gateway = FakeAuthGateway(initial: _codeState);
    await _pumpApp(tester, gateway);

    await tester.enterText(find.byType(TextField), '12');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();

    expect(find.text('Enter the digits of the code.'), findsOneWidget);
    expect(gateway.calls, isNot(contains('code')));
  });

  testWidgets('flood wait message includes the delay', (tester) async {
    _surface(tester);
    final gateway = FakeAuthGateway(initial: _codeState)
      ..failNext = const AuthFailure(
        AuthFailureKind.floodWait,
        retryAfterSeconds: 45,
      );
    await _pumpApp(tester, gateway);

    await tester.enterText(find.byType(TextField), '12345');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();
    expect(
      find.text('Too many attempts. Try again in 45 seconds.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'resend is offered only when permitted and is disabled during cooldown',
    (tester) async {
      _surface(tester);
      const withResend = AuthWaitingForCode(
        phoneNumber: '8801712345678',
        delivery: CodeDelivery.sms,
        codeLength: 5,
        canResend: true,
        resendTimeoutSeconds: 30,
      );
      await _pumpApp(tester, FakeAuthGateway(initial: withResend));
      expect(find.text('Send another way in 30s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 31));
      expect(find.text('Send code another way'), findsOneWidget);

      // And absent when Telegram offers no other method.
      await _pumpApp(tester, FakeAuthGateway(initial: _codeState));
      expect(find.text('Send code another way'), findsNothing);
    },
  );

  testWidgets('"use a different number" cancels the pending login', (
    tester,
  ) async {
    _surface(tester);
    final gateway = FakeAuthGateway(initial: _codeState);
    gateway.onSuccess = (call, _) {
      if (call == 'cancel') gateway.emit(const AuthWaitingForPhone());
    };
    await _pumpApp(tester, gateway);

    await tester.tap(find.text('Use a different number'));
    await tester.pumpAndSettle();
    expect(gateway.calls, contains('cancel'));
  });

  testWidgets('password screen hides the password by default', (tester) async {
    _surface(tester);
    await _pumpApp(
      tester,
      FakeAuthGateway(initial: const AuthWaitingForPassword()),
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).obscureText,
      isTrue,
    );
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).obscureText,
      isFalse,
    );
  });

  testWidgets('missing API credentials are explained, not hidden', (
    tester,
  ) async {
    _surface(tester);
    await _pumpApp(tester, FakeAuthGateway(initial: const AuthNotConfigured()));
    expect(find.text('Telegram API credentials are missing'), findsOneWidget);
  });

  testWidgets('startup failure offers retry', (tester) async {
    _surface(tester);
    final gateway = FakeAuthGateway(
      initial: const AuthStartupFailed(
        AuthFailure(AuthFailureKind.nativeUnavailable),
      ),
    );
    await _pumpApp(tester, gateway);
    expect(
      find.text('The Telegram engine could not be loaded on this device.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(gateway.calls.where((c) => c == 'initialize'), hasLength(2));
  });

  testWidgets('unsupported sign-in step is explained', (tester) async {
    _surface(tester);
    await _pumpApp(
      tester,
      FakeAuthGateway(initial: const AuthUnsupportedStep('x')),
    );
    expect(find.text('This sign-in step is not supported yet'), findsOneWidget);
  });

  testWidgets('revoked session shows a sign-in-again prompt', (tester) async {
    _surface(tester);
    await _pumpApp(tester, FakeAuthGateway(initial: const AuthSessionEnded()));
    expect(find.text('You were signed out'), findsOneWidget);
    expect(find.text('Sign in again'), findsOneWidget);
  });

  testWidgets('connection status follows the gateway', (tester) async {
    _surface(tester);
    final gateway = FakeAuthGateway(initial: const AuthAuthorized(_account));
    await _pumpApp(tester, gateway);
    expect(find.text('Connected'), findsOneWidget);
    gateway.emitConnection(ConnectionStatus.waitingForNetwork);
    await tester.pumpAndSettle();
    expect(find.text('Waiting for network'), findsOneWidget);
  });

  testWidgets('wide windows use a navigation rail, narrow ones a bottom bar', (
    tester,
  ) async {
    final gateway = FakeAuthGateway(initial: const AuthAuthorized(_account));

    _surface(tester, width: 1200, height: 800);
    await _pumpApp(tester, gateway);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    _surface(tester, width: 420, height: 800);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  testWidgets('Bangla locale is applied', (tester) async {
    _surface(tester);
    tester.platformDispatcher.localesTestValue = const [Locale('bn')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await _pumpApp(tester, FakeAuthGateway());
    expect(find.text('টেলিগ্রাম সংযুক্ত করুন'), findsOneWidget);
  });
}
