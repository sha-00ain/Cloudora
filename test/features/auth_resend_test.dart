import 'package:cloudora/app/cloudora_app.dart';
import 'package:cloudora/domain/auth/auth_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

const _cooldownLabel = 'Send another way in 30s';
const _readyLabel = 'Send code another way';

const _resendOffered = AuthWaitingForCode(
  phoneNumber: '8801712345678',
  delivery: CodeDelivery.sms,
  codeLength: 5,
  canResend: true,
  resendTimeoutSeconds: 30,
);

const _resendOfferedNoWait = AuthWaitingForCode(
  phoneNumber: '8801712345678',
  delivery: CodeDelivery.sms,
  codeLength: 5,
  canResend: true,
);

const _resendNotOffered = AuthWaitingForCode(
  phoneNumber: '8801712345678',
  delivery: CodeDelivery.telegramApp,
  codeLength: 5,
  canResend: false,
);

void _surface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

// Each scenario pumps exactly one app. Pumping a second CloudoraApp into the
// same tester would reuse the first app's State (and its gateway).
Future<FakeAuthGateway> _pumpCodeScreen(
  WidgetTester tester,
  AuthWaitingForCode state,
) async {
  _surface(tester);
  final gateway = FakeAuthGateway(initial: state);
  await tester.pumpWidget(CloudoraApp(gateway: gateway));
  await tester.pumpAndSettle();
  return gateway;
}

Finder _resendButton(String label) =>
    find.widgetWithText(OutlinedButton, label);

VoidCallback? _onPressed(WidgetTester tester, String label) =>
    tester.widget<OutlinedButton>(_resendButton(label)).onPressed;

void main() {
  group('resend code', () {
    testWidgets('is visible but disabled during the cooldown', (tester) async {
      final gateway = await _pumpCodeScreen(tester, _resendOffered);

      expect(_resendButton(_cooldownLabel), findsOneWidget);
      expect(_onPressed(tester, _cooldownLabel), isNull);
      expect(find.text(_readyLabel), findsNothing);

      // Tapping the disabled button must not reach the gateway.
      await tester.tap(_resendButton(_cooldownLabel));
      await tester.pump();
      expect(gateway.calls, isNot(contains('resend')));

      // The countdown is live.
      await tester.pump(const Duration(seconds: 10));
      expect(_resendButton('Send another way in 20s'), findsOneWidget);
      expect(_onPressed(tester, 'Send another way in 20s'), isNull);
    });

    testWidgets('becomes active after the cooldown and sends once', (
      tester,
    ) async {
      final gateway = await _pumpCodeScreen(tester, _resendOffered);

      await tester.pump(const Duration(seconds: 31));
      expect(find.text(_cooldownLabel), findsNothing);
      expect(_resendButton(_readyLabel), findsOneWidget);
      expect(_onPressed(tester, _readyLabel), isNotNull);

      await tester.tap(_resendButton(_readyLabel));
      await tester.pump();
      expect(gateway.calls.where((c) => c == 'resend'), hasLength(1));
    });

    testWidgets('is active immediately when Telegram asks for no wait', (
      tester,
    ) async {
      await _pumpCodeScreen(tester, _resendOfferedNoWait);

      expect(_resendButton(_readyLabel), findsOneWidget);
      expect(_onPressed(tester, _readyLabel), isNotNull);
    });

    testWidgets('is absent when Telegram offers no other method', (
      tester,
    ) async {
      final gateway = await _pumpCodeScreen(tester, _resendNotOffered);

      expect(find.text(_readyLabel), findsNothing);
      expect(find.textContaining('Send another way in'), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
      expect(gateway.calls, isNot(contains('resend')));
    });
  });
}
