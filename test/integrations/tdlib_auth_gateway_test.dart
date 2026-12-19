import 'dart:convert';

import 'package:cloudora/domain/auth/auth_gateway.dart';
import 'package:cloudora/domain/auth/auth_state.dart';
import 'package:cloudora/integrations/telegram/session_key_store.dart';
import 'package:cloudora/integrations/telegram/td_config.dart';
import 'package:cloudora/integrations/telegram/td_transport.dart';
import 'package:cloudora/integrations/telegram/tdlib_auth_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

const _keyName = 'cloudora.tdlib.db_key.v1';

TdConfig _config({int apiId = 12345, String apiHash = 'hash-placeholder'}) =>
    TdConfig(
      apiId: apiId,
      apiHash: apiHash,
      databaseDirectory: '/tmp/db',
      filesDirectory: '/tmp/files',
      languageCode: 'en',
      deviceModel: 'Test',
      systemVersion: 'test',
      applicationVersion: '0.0.0',
    );

class _Harness {
  _Harness({TdConfig? config, this.storeHasKey = false}) {
    if (storeHasKey) {
      secrets.values[_keyName] = base64Encode(List<int>.filled(32, 7));
    }
    gateway = TdlibAuthGateway(
      transportFactory: () async {
        if (factoryError != null) throw factoryError!;
        final t = FakeTdTransport(server);
        transports.add(t);
        return t;
      },
      keyStore: SessionKeyStore(secrets),
      config: config ?? _config(),
      deleteLocalData: () async {
        deleteCalls++;
        server.hasStoredSession = false;
      },
      logoutTimeout: const Duration(seconds: 2),
    );
  }

  final bool storeHasKey;
  final server = FakeTdServer();
  final secrets = InMemorySecretStore();
  final transports = <FakeTdTransport>[];
  Object? factoryError;
  var deleteCalls = 0;
  late final TdlibAuthGateway gateway;

  FakeTdTransport get current => transports.last;
}

void main() {
  group('start-up', () {
    test(
      'without API credentials reports not configured and never starts',
      () async {
        final h = _Harness(config: _config(apiId: 0, apiHash: ''));
        await h.gateway.initialize();
        expect(h.gateway.state, isA<AuthNotConfigured>());
        expect(h.transports, isEmpty);
        await h.gateway.dispose();
      },
    );

    test('fresh install reaches the phone step and sends parameters', () async {
      final h = _Harness();
      await h.gateway.initialize();
      await until<AuthWaitingForPhone>(h.gateway);

      final params = h.current.sent.firstWhere(
        (r) => r['@type'] == 'setTdlibParameters',
      );
      expect(params['api_id'], 12345);
      expect(params['use_test_dc'], isFalse);
      expect(
        params['use_secret_chats'],
        isFalse,
      ); // default config: no secret chats
      expect(
        base64Decode(params['database_encryption_key'] as String),
        hasLength(32),
      );
      // A brand-new key means any old database is unreadable and is discarded.
      expect(h.deleteCalls, 1);
      await h.gateway.dispose();
    });

    test('initialize is idempotent (no duplicate client)', () async {
      final h = _Harness();
      await Future.wait([h.gateway.initialize(), h.gateway.initialize()]);
      await h.gateway.initialize();
      await until<AuthWaitingForPhone>(h.gateway);
      expect(h.transports, hasLength(1));
      await h.gateway.dispose();
    });

    test('native library failure becomes nativeUnavailable', () async {
      final h = _Harness()..factoryError = ArgumentError('no library');
      await h.gateway.initialize();
      final s = h.gateway.state as AuthStartupFailed;
      expect(s.failure.kind, AuthFailureKind.nativeUnavailable);
      await h.gateway.dispose();
    });

    test(
      'unopenable database discards local data and reports session ended',
      () async {
        final h = _Harness(storeHasKey: true);
        h.server.setParametersFails = true;
        await h.gateway.initialize();
        await until<AuthSessionEnded>(h.gateway);
        expect(h.secrets.deleteAllCalls, 1);
        expect(h.transports.single.closed, isTrue);
        await h.gateway.dispose();
      },
    );
  });

  group('session restoration', () {
    test(
      'stored session goes straight to authorized with account info',
      () async {
        final h = _Harness(storeHasKey: true);
        h.server.hasStoredSession = true;
        await h.gateway.initialize();
        await until<AuthAuthorized>(h.gateway);
        await settle();

        final s = h.gateway.state as AuthAuthorized;
        expect(s.account?.displayName, 'Test User');
        expect(s.account?.username, 'testuser');
        expect(s.account?.phoneNumber, '+8801712345678');
        // Existing key: the database is kept, not deleted.
        expect(h.deleteCalls, 0);
        await h.gateway.dispose();
      },
    );
  });

  group('generic request (used by the file index)', () {
    test('is refused before sign-in', () async {
      final h = _Harness(storeHasKey: true);
      await h.gateway.initialize();
      await until<AuthWaitingForPhone>(h.gateway);
      expect(
        () => h.gateway.request(<String, dynamic>{'@type': 'getMe'}),
        throwsA(isA<AuthFailure>()),
      );
      await h.gateway.dispose();
    });

    test('is forwarded once signed in', () async {
      final h = _Harness(storeHasKey: true);
      h.server.hasStoredSession = true;
      await h.gateway.initialize();
      await until<AuthAuthorized>(h.gateway);
      await settle();
      final me = await h.gateway.request(<String, dynamic>{'@type': 'getMe'});
      expect(me['@type'], 'user');
      await h.gateway.dispose();
    });
  });

  group('login flow', () {
    test('phone -> code (Telegram app) -> authorized', () async {
      final h = _Harness();
      await h.gateway.initialize();
      await until<AuthWaitingForPhone>(h.gateway);

      await h.gateway.submitPhoneNumber('+8801712345678');
      final code = await until<AuthWaitingForCode>(h.gateway);
      expect(code.delivery, CodeDelivery.telegramApp);
      expect(code.codeLength, 5);
      expect(code.canResend, isFalse);
      expect(code.phoneNumber, '8801712345678');

      await h.gateway.submitCode('12345');
      await until<AuthAuthorized>(h.gateway);
      await h.gateway.dispose();
    });

    test('SMS delivery with resend offered, then resend', () async {
      final h = _Harness();
      h.server
        ..codeViaSms = true
        ..codeCanResend = true;
      await h.gateway.initialize();
      await until<AuthWaitingForPhone>(h.gateway);
      await h.gateway.submitPhoneNumber('+8801712345678');
      final code = await until<AuthWaitingForCode>(h.gateway);
      expect(code.delivery, CodeDelivery.sms);
      expect(code.canResend, isTrue);
      expect(code.resendTimeoutSeconds, 30);

      await h.gateway.resendCode();
      expect(
        h.current.sent.any((r) => r['@type'] == 'resendAuthenticationCode'),
        isTrue,
      );
      await h.gateway.dispose();
    });

    test('resend is refused when Telegram offers no other method', () async {
      final h = _Harness();
      await h.gateway.initialize();
      await until<AuthWaitingForPhone>(h.gateway);
      await h.gateway.submitPhoneNumber('+8801712345678');
      await until<AuthWaitingForCode>(h.gateway);
      expect(h.gateway.resendCode, throwsA(isA<AuthFailure>()));
      await h.gateway.dispose();
    });

    test('invalid phone is reported and the step is kept', () async {
      final h = _Harness();
      h.server.phoneError = 'PHONE_NUMBER_INVALID';
      await h.gateway.initialize();
      await until<AuthWaitingForPhone>(h.gateway);
      await expectLater(
        h.gateway.submitPhoneNumber('+1'),
        throwsA(
          isA<AuthFailure>().having(
            (f) => f.kind,
            'kind',
            AuthFailureKind.invalidPhone,
          ),
        ),
      );
      expect(h.gateway.state, isA<AuthWaitingForPhone>());
      await h.gateway.dispose();
    });

    test('flood wait carries the retry delay', () async {
      final h = _Harness();
      h.server
        ..phoneError = 'FLOOD_WAIT_42'
        ..phoneErrorCode = 420;
      await h.gateway.initialize();
      await until<AuthWaitingForPhone>(h.gateway);
      await expectLater(
        h.gateway.submitPhoneNumber('+8801712345678'),
        throwsA(
          isA<AuthFailure>()
              .having((f) => f.kind, 'kind', AuthFailureKind.floodWait)
              .having((f) => f.retryAfterSeconds, 'retry', 42),
        ),
      );
      await h.gateway.dispose();
    });

    for (final entry in {
      'PHONE_CODE_INVALID': AuthFailureKind.invalidCode,
      'PHONE_CODE_EXPIRED': AuthFailureKind.expiredCode,
    }.entries) {
      test(
        '${entry.key} maps to ${entry.value.name} and keeps the code step',
        () async {
          final h = _Harness();
          h.server.codeError = entry.key;
          await h.gateway.initialize();
          await until<AuthWaitingForPhone>(h.gateway);
          await h.gateway.submitPhoneNumber('+8801712345678');
          await until<AuthWaitingForCode>(h.gateway);
          await expectLater(
            h.gateway.submitCode('00000'),
            throwsA(
              isA<AuthFailure>().having((f) => f.kind, 'kind', entry.value),
            ),
          );
          expect(h.gateway.state, isA<AuthWaitingForCode>());
          await h.gateway.dispose();
        },
      );
    }

    test('two-step verification: wrong then right password', () async {
      final h = _Harness();
      h.server.requiresPassword = true;
      await h.gateway.initialize();
      await until<AuthWaitingForPhone>(h.gateway);
      await h.gateway.submitPhoneNumber('+8801712345678');
      await until<AuthWaitingForCode>(h.gateway);
      await h.gateway.submitCode('12345');
      final pw = await until<AuthWaitingForPassword>(h.gateway);
      expect(pw.hint, 'my hint');

      await expectLater(
        h.gateway.submitPassword('nope'),
        throwsA(
          isA<AuthFailure>().having(
            (f) => f.kind,
            'kind',
            AuthFailureKind.wrongPassword,
          ),
        ),
      );
      expect(h.gateway.state, isA<AuthWaitingForPassword>());

      await h.gateway.submitPassword('right-password');
      await until<AuthAuthorized>(h.gateway);
      await h.gateway.dispose();
    });

    test(
      'submitting in the wrong state is rejected without a request',
      () async {
        final h = _Harness();
        await h.gateway.initialize();
        await until<AuthWaitingForPhone>(h.gateway);
        expect(
          () => h.gateway.submitCode('12345'),
          throwsA(isA<AuthFailure>()),
        );
        expect(
          () => h.gateway.submitPassword('x'),
          throwsA(isA<AuthFailure>()),
        );
        expect(
          h.current.sent.where((r) => r['@type'] == 'checkAuthenticationCode'),
          isEmpty,
        );
        await h.gateway.dispose();
      },
    );

    test('the premium-purchase step is reported as unsupported', () async {
      final h = _Harness();
      h.server.extraStateOnStart = 'authorizationStateWaitPremiumPurchase';
      await h.gateway.initialize();
      final s = await until<AuthUnsupportedStep>(h.gateway);
      expect(s.stepName, 'authorizationStateWaitPremiumPurchase');
      await h.gateway.dispose();
    });

    test('e-mail, QR and sign-up steps have their own states', () async {
      final cases = <String, Type>{
        'authorizationStateWaitEmailAddress': AuthWaitingForEmail,
        'authorizationStateWaitEmailCode': AuthWaitingForEmailCode,
        'authorizationStateWaitOtherDeviceConfirmation': AuthWaitingForQr,
        'authorizationStateWaitRegistration': AuthWaitingForRegistration,
      };
      for (final entry in cases.entries) {
        final h = _Harness();
        h.server.extraStateOnStart = entry.key;
        await h.gateway.initialize();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(h.gateway.state.runtimeType, entry.value, reason: entry.key);
        await h.gateway.dispose();
      }
    });

    test('cancelLogin returns to the phone step on a fresh client', () async {
      final h = _Harness();
      await h.gateway.initialize();
      await until<AuthWaitingForPhone>(h.gateway);
      await h.gateway.submitPhoneNumber('+8801712345678');
      await until<AuthWaitingForCode>(h.gateway);

      await h.gateway.cancelLogin();
      await until<AuthWaitingForPhone>(h.gateway);
      expect(h.transports, hasLength(2));
      expect(h.transports.first.closed, isTrue);
      await h.gateway.dispose();
    });
  });

  group('logout and session end', () {
    Future<_Harness> authorized() async {
      final h = _Harness(storeHasKey: true);
      h.server.hasStoredSession = true;
      await h.gateway.initialize();
      await until<AuthAuthorized>(h.gateway);
      await settle();
      return h;
    }

    test(
      'logout revokes remotely, wipes local data and key, returns to phone',
      () async {
        final h = await authorized();
        final oldKey = h.secrets.values[_keyName];
        final result = await h.gateway.logOut();

        expect(result, LogoutResult.sessionRevokedAndLocalDeleted);
        expect(h.secrets.deleteAllCalls, greaterThanOrEqualTo(1));
        expect(h.deleteCalls, greaterThanOrEqualTo(1));
        await until<AuthWaitingForPhone>(h.gateway);
        expect(h.transports.first.closed, isTrue);
        expect(h.transports, hasLength(2));
        // The deleted session is not silently restored: the old key is gone and
        // the new client runs with a different one.
        expect(h.secrets.values[_keyName], isNot(oldKey));
        expect(h.server.hasStoredSession, isFalse);
        await h.gateway.dispose();
      },
    );

    test(
      'logout while Telegram is unreachable still wipes local data and says so',
      () async {
        final h = await authorized();
        final oldKey = h.secrets.values[_keyName];
        h.server.logOutFails = true;
        final result = await h.gateway.logOut();

        expect(result, LogoutResult.localDeletedRemoteUnconfirmed);
        expect(h.deleteCalls, greaterThanOrEqualTo(1));
        expect(h.secrets.values[_keyName], isNot(oldKey));
        await until<AuthWaitingForPhone>(h.gateway);
        await h.gateway.dispose();
      },
    );

    test(
      'session revoked by Telegram ends the session and wipes local data',
      () async {
        final h = await authorized();
        h.current.emitState('authorizationStateLoggingOut');
        h.current.emitState('authorizationStateClosed');
        await until<AuthSessionEnded>(h.gateway);
        expect(h.deleteCalls, greaterThanOrEqualTo(1));
        expect(h.secrets.deleteAllCalls, greaterThanOrEqualTo(1));
        await h.gateway.dispose();
      },
    );

    test('a session-ended gateway can sign in again via initialize', () async {
      final h = await authorized();
      h.current.emitState('authorizationStateClosed');
      await until<AuthSessionEnded>(h.gateway);
      await h.gateway.initialize();
      await until<AuthWaitingForPhone>(h.gateway);
      await h.gateway.dispose();
    });
  });

  group('connection status', () {
    test('maps TDLib connection states', () async {
      final h = _Harness();
      await h.gateway.initialize();
      await until<AuthWaitingForPhone>(h.gateway);

      final seen = <ConnectionStatus>[];
      final sub = h.gateway.connectionChanges.listen(seen.add);
      for (final t in [
        'connectionStateWaitingForNetwork',
        'connectionStateUpdating',
        'connectionStateReady',
      ]) {
        h.current.emit(<String, dynamic>{
          '@type': 'updateConnectionState',
          'state': <String, dynamic>{'@type': t},
        });
      }
      await settle();
      await sub.cancel();

      expect(seen, [
        ConnectionStatus.waitingForNetwork,
        ConnectionStatus.updating,
        ConnectionStatus.ready,
      ]);
      expect(h.gateway.connection, ConnectionStatus.ready);
      await h.gateway.dispose();
    });
  });

  test('secrets never appear in thrown failures', () {
    const failure = AuthFailure(AuthFailureKind.invalidCode);
    expect(failure.toString(), isNot(contains('12345')));
    expect(
      const TdError(400, 'PHONE_CODE_INVALID').toString(),
      isNot(contains('password')),
    );
  });
}
