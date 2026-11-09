/// Provider-independent authentication state. The UI only ever sees these
/// types; it never sees raw TDLib objects, handles, or tokens.
sealed class AuthState {
  const AuthState();
}

/// The client is starting (native library, database, parameters).
final class AuthInitializing extends AuthState {
  const AuthInitializing();
}

/// The build has no Telegram API credentials (api_id / api_hash).
final class AuthNotConfigured extends AuthState {
  const AuthNotConfigured();
}

/// The native library or TDLib failed to start.
final class AuthStartupFailed extends AuthState {
  const AuthStartupFailed(this.failure);
  final AuthFailure failure;
}

/// Ready to receive a phone number.
final class AuthWaitingForPhone extends AuthState {
  const AuthWaitingForPhone();
}

/// How Telegram delivered the login code.
enum CodeDelivery { telegramApp, sms, call, other }

/// Telegram sent a code; waiting for the user to enter it.
final class AuthWaitingForCode extends AuthState {
  const AuthWaitingForCode({
    required this.phoneNumber,
    required this.delivery,
    required this.codeLength,
    required this.canResend,
    this.resendTimeoutSeconds = 0,
  });

  final String phoneNumber;
  final CodeDelivery delivery;
  final int codeLength;

  /// True when Telegram offered another delivery method.
  final bool canResend;

  /// Seconds Telegram asks the client to wait before resending (0 = none).
  final int resendTimeoutSeconds;
}

/// Two-step verification password required.
final class AuthWaitingForPassword extends AuthState {
  const AuthWaitingForPassword({this.hint = ''});

  /// Password hint set by the account owner (may be empty).
  final String hint;
}

/// Telegram wants an e-mail address to send the login code to.
final class AuthWaitingForEmail extends AuthState {
  const AuthWaitingForEmail();
}

/// Telegram sent a code to the user's e-mail address.
final class AuthWaitingForEmailCode extends AuthState {
  const AuthWaitingForEmailCode({
    required this.emailPattern,
    required this.codeLength,
  });

  /// Masked address from Telegram, e.g. `a***@gmail.com`.
  final String emailPattern;
  final int codeLength;
}

/// QR login: the user approves this device from Telegram on another device.
/// [link] is the `tg://login?...` link to show as a QR code; Telegram replaces
/// it every half minute or so.
final class AuthWaitingForQr extends AuthState {
  const AuthWaitingForQr(this.link);
  final String link;
}

/// The number has no Telegram account yet: Telegram wants a name to sign up.
final class AuthWaitingForRegistration extends AuthState {
  const AuthWaitingForRegistration();
}

/// Telegram asked for a step Cloudora does not support yet
/// (currently only the premium purchase step).
final class AuthUnsupportedStep extends AuthState {
  const AuthUnsupportedStep(this.stepName);

  /// Technical state name for diagnostics only; never shown as raw text.
  final String stepName;
}

/// Authorised. [account] may be null briefly until the profile loads.
final class AuthAuthorized extends AuthState {
  const AuthAuthorized(this.account);
  final AccountInfo? account;
}

/// A logout is in progress.
final class AuthLoggingOut extends AuthState {
  const AuthLoggingOut();
}

/// The authorised session ended without the user asking (revoked or expired).
final class AuthSessionEnded extends AuthState {
  const AuthSessionEnded();
}

/// Account details available from the client. No tokens or session data.
final class AccountInfo {
  const AccountInfo({
    required this.displayName,
    this.username,
    this.phoneNumber,
    this.photoFileId,
  });

  /// Telegram file id of the small profile photo, if there is one.
  final int? photoFileId;

  final String displayName;
  final String? username;
  final String? phoneNumber;
}

/// Link health, independent of the authorization state.
enum ConnectionStatus { connecting, updating, ready, waitingForNetwork }

enum AuthFailureKind {
  invalidPhone,
  invalidCode,
  invalidEmail,
  expiredCode,
  wrongPassword,
  floodWait,
  network,
  timeout,
  sessionRevoked,
  nativeUnavailable,
  notConfigured,
  unsupportedStep,
  cancelled,
  unknown,
}

/// A user-presentable failure. Carries no secrets and no stack traces.
final class AuthFailure implements Exception {
  const AuthFailure(this.kind, {this.retryAfterSeconds});

  final AuthFailureKind kind;

  /// Set for [AuthFailureKind.floodWait].
  final int? retryAfterSeconds;

  @override
  String toString() => 'AuthFailure(${kind.name})';
}
