import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Minimal secret storage abstraction so the logic can be tested without a
/// platform plugin.
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<void> deleteAll();
}

/// Production [SecretStore]. Android: Keystore-backed encryption via
/// flutter_secure_storage. Windows: DPAPI-protected storage via the plugin's
/// Windows implementation. See docs/SECURITY.md for what this does and does
/// not protect.
final class PlatformSecretStore implements SecretStore {
  PlatformSecretStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<void> deleteAll() => _storage.deleteAll();
}

/// Result of [SessionKeyStore.getOrCreateDatabaseKey].
final class DatabaseKey {
  const DatabaseKey(this.base64Value, {required this.freshlyCreated});

  /// 32 random bytes, base64. Sent to TDLib as `database_encryption_key`.
  final String base64Value;

  /// True when no key existed, so any pre-existing TDLib database on disk can
  /// no longer be opened and must be discarded.
  final bool freshlyCreated;
}

/// Holds the random key that encrypts TDLib's local database. The Telegram
/// login session itself lives inside that encrypted database; this key is
/// the only secret Cloudora stores separately.
final class SessionKeyStore {
  /// [accountId] gives every account its own key, so signing one out can
  /// never make another account's database unreadable. The first account
  /// (`main`) keeps the original key name, so nothing changes for it.
  SessionKeyStore(this._store, {String accountId = 'main', Random? random})
    : _keyName = accountId == 'main'
          ? _baseName
          : '$_baseName.$accountId',
      _random = random ?? Random.secure();

  static const _baseName = 'cloudora.tdlib.db_key.v1';
  final String _keyName;

  final SecretStore _store;
  final Random _random;

  Future<DatabaseKey> getOrCreateDatabaseKey() async {
    final existing = await _store.read(_keyName);
    if (existing != null && existing.isNotEmpty) {
      return DatabaseKey(existing, freshlyCreated: false);
    }
    final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
    final key = base64Encode(bytes);
    await _store.write(_keyName, key);
    return DatabaseKey(key, freshlyCreated: true);
  }

  /// Removes this account's key (only) so its deleted session can never be
  /// reopened.
  Future<void> deleteAll() => _store.delete(_keyName);
}
