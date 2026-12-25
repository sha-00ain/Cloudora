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

enum ProxyKind { socks5, http, mtproto }

/// One saved proxy. Secrets (password, MTProto secret) are never read back.
final class ProxyInfo {
  const ProxyInfo({
    required this.id,
    required this.server,
    required this.port,
    required this.kind,
    required this.enabled,
  });

  final int id;
  final String server;
  final int port;
  final ProxyKind kind;
  final bool enabled;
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

  /// Saved proxies. At most one is enabled.
  Future<List<ProxyInfo>> proxies();

  /// Adds a proxy and turns it on when [enable]. [secret] is the MTProto
  /// secret; [username] and [password] are for SOCKS5 and HTTP.
  Future<void> addProxy({
    required String server,
    required int port,
    required ProxyKind kind,
    String username = '',
    String password = '',
    String secret = '',
    bool enable = true,
  });

  Future<void> enableProxy(int id);
  Future<void> disableProxy();
  Future<void> removeProxy(int id);
}

/// Account-wide options from Telegram's Privacy & Security page that sit
/// beside the main [SecurityGateway].
abstract interface class AccountToolsGateway {
  /// Days of inactivity after which the account is deleted.
  Future<int> accountTtlDays();
  Future<void> setAccountTtlDays(int days);

  /// Forgets saved payment and shipping information.
  Future<void> clearPaymentInfo();

  /// Removes the phone contacts that were uploaded to Telegram.
  Future<void> deleteSyncedContacts();

  /// Default auto-delete timer for new chats (0 = off).
  Future<void> setDefaultAutoDelete(int seconds);

  /// Whether frequent contacts are suggested in search.
  Future<void> setSuggestFrequent(bool on);

  /// Resets every notification setting (chats, groups, channels) to default.
  Future<void> resetNotifications();
}

typedef SecurityGatewayFactory = SecurityGateway Function();

/// A website where the account was used to sign in with Telegram.
final class ConnectedWebsite {
  const ConnectedWebsite({
    required this.id,
    required this.domain,
    required this.botName,
    required this.browser,
    required this.location,
    required this.lastActive,
  });
  final String id;
  final String domain;
  final String botName;
  final String browser;
  final String location;
  final DateTime lastActive;
}

/// Websites signed in through "Log in with Telegram". Separate from
/// [SecurityGateway] so existing implementers stay valid.
abstract interface class WebsitesGateway {
  Future<List<ConnectedWebsite>> connectedWebsites();
  Future<void> disconnectWebsite(String id);
  Future<void> disconnectAllWebsites();
}
