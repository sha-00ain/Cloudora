import 'dart:async';

import 'package:cloudora/domain/auth/auth_gateway.dart';
import 'package:cloudora/domain/auth/auth_state.dart';
import 'package:cloudora/features/auth/auth_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

void main() {
  late FakeAuthGateway gateway;
  late AuthController controller;

  setUp(() {
    gateway = FakeAuthGateway();
    controller = AuthController(gateway);
  });

  tearDown(() async {
    controller.dispose();
    await gateway.dispose();
  });

  test('mirrors gateway state changes', () async {
    expect(controller.state, isA<AuthWaitingForPhone>());
    gateway.emit(const AuthWaitingForPassword(hint: 'h'));
    await settle();
    expect(controller.state, isA<AuthWaitingForPassword>());
  });

  test(
    'failure is exposed, busy resets, and the next step clears the error',
    () async {
      gateway.failNext = const AuthFailure(AuthFailureKind.invalidPhone);
      await controller.submitPhone('+8801712345678');
      expect(controller.error?.kind, AuthFailureKind.invalidPhone);
      expect(controller.busy, isFalse);

      gateway.emit(
        const AuthWaitingForCode(
          phoneNumber: '8801712345678',
          delivery: CodeDelivery.sms,
          codeLength: 5,
          canResend: false,
        ),
      );
      await settle();
      expect(controller.error, isNull);
    },
  );

  test(
    'unexpected exceptions become a generic failure without details',
    () async {
      gateway.onSuccess = (_, _) => throw StateError('secret detail');
      await controller.submitCode('12345');
      expect(controller.error?.kind, AuthFailureKind.unknown);
    },
  );

  test('duplicate submissions while busy are ignored', () async {
    gateway.block = Completer<void>();
    final first = controller.submitPhone('+8801712345678');
    await settle();
    expect(controller.busy, isTrue);

    await controller.submitPhone('+8801712345678'); // ignored
    expect(gateway.calls.where((c) => c == 'phone'), hasLength(1));

    gateway.block!.complete();
    await first;
    expect(controller.busy, isFalse);
  });

  test('error can be cleared while the user edits', () async {
    gateway.failNext = const AuthFailure(AuthFailureKind.invalidCode);
    await controller.submitCode('00000');
    expect(controller.error, isNotNull);
    controller.clearError();
    expect(controller.error, isNull);
  });

  test('logout result is handed out exactly once', () async {
    gateway.logoutResult = LogoutResult.localDeletedRemoteUnconfirmed;
    await controller.logOut();
    expect(
      controller.takeLogoutResult(),
      LogoutResult.localDeletedRemoteUnconfirmed,
    );
    expect(controller.takeLogoutResult(), isNull);
  });

  test('connection changes are forwarded', () async {
    gateway.emitConnection(ConnectionStatus.waitingForNetwork);
    await settle();
    expect(controller.connection, ConnectionStatus.waitingForNetwork);
  });

  test('start, resend and cancel reach the gateway', () async {
    await controller.start();
    await controller.resendCode();
    await controller.cancelLogin();
    expect(gateway.calls, ['initialize', 'resend', 'cancel']);
  });
}
