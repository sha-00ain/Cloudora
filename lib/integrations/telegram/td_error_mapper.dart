import 'dart:async';

import '../../domain/auth/auth_state.dart';
import 'td_transport.dart';

/// Maps TDLib / Telegram errors to user-presentable [AuthFailure]s.
/// The raw message is deliberately dropped so nothing sensitive is surfaced.
AuthFailure mapTdError(Object error) {
  if (error is AuthFailure) return error;
  if (error is TimeoutException) {
    return const AuthFailure(AuthFailureKind.timeout);
  }
  if (error is TdError) {
    final m = error.message.toUpperCase();

    if (error.code == 420 || m.startsWith('FLOOD_WAIT')) {
      return AuthFailure(
        AuthFailureKind.floodWait,
        retryAfterSeconds: _firstInt(m),
      );
    }
    if (error.code == 429 || m.contains('TOO MANY REQUESTS')) {
      return AuthFailure(
        AuthFailureKind.floodWait,
        retryAfterSeconds: _firstInt(m),
      );
    }
    if (m.contains('PHONE_NUMBER_INVALID') ||
        m.contains('PHONE_NUMBER_BANNED') ||
        m.contains('PHONE_NUMBER_FLOOD')) {
      return AuthFailure(
        m.contains('FLOOD')
            ? AuthFailureKind.floodWait
            : AuthFailureKind.invalidPhone,
      );
    }
    if (m.contains('EMAIL_ADDRESS_INVALID') ||
        m.contains('EMAIL_INVALID') ||
        m.contains('EMAIL_NOWAIT_PENDING')) {
      return const AuthFailure(AuthFailureKind.invalidEmail);
    }
    if (m.contains('EMAIL_CODE_INVALID') || m.contains('CODE_INVALID')) {
      return const AuthFailure(AuthFailureKind.invalidCode);
    }
    if (m.contains('PHONE_CODE_EXPIRED')) {
      return const AuthFailure(AuthFailureKind.expiredCode);
    }
    if (m.contains('PHONE_CODE_INVALID') || m.contains('PHONE_CODE_EMPTY')) {
      return const AuthFailure(AuthFailureKind.invalidCode);
    }
    if (m.contains('PASSWORD_HASH_INVALID') || m.contains('PASSWORD_INVALID')) {
      return const AuthFailure(AuthFailureKind.wrongPassword);
    }
    if (m.contains('API_ID_INVALID') || m.contains('API_ID_PUBLISHED_FLOOD')) {
      return const AuthFailure(AuthFailureKind.notConfigured);
    }
    if (error.code == 401 ||
        m.contains('SESSION_REVOKED') ||
        m.contains('AUTH_KEY_UNREGISTERED') ||
        m.contains('USER_DEACTIVATED')) {
      return const AuthFailure(AuthFailureKind.sessionRevoked);
    }
    if (m.contains('TIMEOUT')) {
      return const AuthFailure(AuthFailureKind.timeout);
    }
    if (m.contains('NETWORK') || m.contains('CONNECTION')) {
      return const AuthFailure(AuthFailureKind.network);
    }
  }
  return const AuthFailure(AuthFailureKind.unknown);
}

int? _firstInt(String text) {
  final match = RegExp(r'\d+').firstMatch(text);
  return match == null ? null : int.tryParse(match.group(0)!);
}
