import 'dart:convert';

import '../../domain/security/passcode_service.dart';
import 'session_key_store.dart';

/// Keeps the passcode record (salt, hash, timeout) in the platform's secure
/// storage.
final class SecretPasscodeStore implements PasscodeStore {
  SecretPasscodeStore(this._secrets);

  static const _key = 'cloudora.passcode.v1';
  final SecretStore _secrets;

  @override
  Future<PasscodeRecord?> read() async {
    final raw = await _secrets.read(_key);
    if (raw == null || raw.isEmpty) return null;
    try {
      return PasscodeRecord.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write(PasscodeRecord record) =>
      _secrets.write(_key, jsonEncode(record.toJson()));

  @override
  Future<void> clear() => _secrets.delete(_key);
}
