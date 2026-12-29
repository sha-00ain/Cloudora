import 'dart:async';

import 'package:cloudora/domain/auth/auth_state.dart';
import 'package:cloudora/integrations/telegram/td_error_mapper.dart';
import 'package:cloudora/integrations/telegram/td_transport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AuthFailureKind kind(TdError e) => mapTdError(e).kind;

  test('invalid phone', () {
    expect(
      kind(const TdError(400, 'PHONE_NUMBER_INVALID')),
      AuthFailureKind.invalidPhone,
    );
  });

  test('invalid and expired code', () {
    expect(
      kind(const TdError(400, 'PHONE_CODE_INVALID')),
      AuthFailureKind.invalidCode,
    );
    expect(
      kind(const TdError(400, 'PHONE_CODE_EMPTY')),
      AuthFailureKind.invalidCode,
    );
    expect(
      kind(const TdError(400, 'PHONE_CODE_EXPIRED')),
      AuthFailureKind.expiredCode,
    );
  });

  test('wrong two-step password', () {
    expect(
      kind(const TdError(400, 'PASSWORD_HASH_INVALID')),
      AuthFailureKind.wrongPassword,
    );
  });

  test('flood wait parses the delay from both message styles', () {
    final a = mapTdError(const TdError(420, 'FLOOD_WAIT_300'));
    expect(a.kind, AuthFailureKind.floodWait);
    expect(a.retryAfterSeconds, 300);

    final b = mapTdError(
      const TdError(429, 'Too Many Requests: retry after 17'),
    );
    expect(b.kind, AuthFailureKind.floodWait);
    expect(b.retryAfterSeconds, 17);
  });

  test('revoked or expired sessions', () {
    expect(
      kind(const TdError(401, 'AUTH_KEY_UNREGISTERED')),
      AuthFailureKind.sessionRevoked,
    );
    expect(
      kind(const TdError(401, 'SESSION_REVOKED')),
      AuthFailureKind.sessionRevoked,
    );
  });

  test('API credential problems', () {
    expect(
      kind(const TdError(400, 'API_ID_INVALID')),
      AuthFailureKind.notConfigured,
    );
    expect(
      kind(const TdError(400, 'API_ID_PUBLISHED_FLOOD')),
      AuthFailureKind.notConfigured,
    );
  });

  test('timeouts and unknown errors', () {
    expect(mapTdError(TimeoutException('x')).kind, AuthFailureKind.timeout);
    expect(kind(const TdError(500, 'SOMETHING_NEW')), AuthFailureKind.unknown);
    expect(mapTdError(StateError('x')).kind, AuthFailureKind.unknown);
  });

  test('AuthFailure passes through unchanged', () {
    const f = AuthFailure(AuthFailureKind.network);
    expect(identical(mapTdError(f), f), isTrue);
  });
}
