/// One signed-in device or app instance of this Telegram account.
final class DeviceSession {
  const DeviceSession({
    required this.id,
    required this.isCurrent,
    required this.application,
    required this.device,
    required this.location,
    required this.lastActive,
    required this.loggedIn,
  });

  final String id;
  final bool isCurrent;

  /// "Telegram Android 11.2", "Cloudora"...
  final String application;

  /// "Samsung SM-S918B, Android 14".
  final String device;

  /// "Dhaka, Bangladesh" (or the IP address when Telegram gives no place).
  final String location;
  final DateTime lastActive;
  final DateTime loggedIn;
}

final class BlockedUser {
  const BlockedUser({required this.id, required this.name});
  final int id;
  final String name;
}

final class PasswordState {
  const PasswordState({
    required this.hasPassword,
    this.hint = '',
    this.hasRecoveryEmail = false,
  });

  final bool hasPassword;
  final String hint;
  final bool hasRecoveryEmail;
}

enum SecurityError { wrongPassword, invalidInput, unknown }

final class SecurityException implements Exception {
  const SecurityException(this.kind);
  final SecurityError kind;

  @override
  String toString() => 'SecurityException($kind)';
}

/// Account security on Telegram: devices, blocked users and the two-step
/// verification password. Cloudora never stores the password; it only hands
/// it to Telegram.
abstract interface class SecurityGateway {
  Future<List<DeviceSession>> sessions();
  Future<void> terminateSession(String id);
  Future<void> terminateOtherSessions();

  Future<List<BlockedUser>> blockedUsers();
  Future<void> unblock(int userId);

  Future<PasswordState> passwordState();

  /// Sets, changes or (with an empty [newPassword]) removes the two-step
  /// verification password. [oldPassword] is required when one is set.
  Future<void> setPassword({
    String oldPassword = '',
    required String newPassword,
    String hint = '',
  });
}

typedef SecurityGatewayFactory = SecurityGateway Function();
