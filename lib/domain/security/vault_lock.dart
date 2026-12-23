import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// How the Vault is locked, on top of (or instead of) the app passcode.
enum VaultLockKind { none, pin, pattern }

/// Salted, slowed hashing of the Vault's PIN or pattern. Only the hash is
/// kept (in the on-device settings file), never the PIN or the pattern.
/// Like the app passcode this keeps onlookers out; it is not protection
/// against someone who can read the device's storage.
abstract final class VaultLock {
  static const int minPin = 4;
  static const int minPatternDots = 4;

  /// A pattern is the dots touched, numbered 0..8 row by row.
  static String patternSecret(List<int> dots) => dots.join('-');

  static bool validPin(String pin) => RegExp(r'^\d{4,8}$').hasMatch(pin);

  static bool validPattern(List<int> dots) =>
      dots.length >= minPatternDots &&
      dots.toSet().length == dots.length &&
      dots.every((d) => d >= 0 && d <= 8);

  static String newSalt([Random? random]) {
    final r = random ?? Random.secure();
    return base64Encode(List<int>.generate(16, (_) => r.nextInt(256)));
  }

  static String hash(String secret, String salt, {int iterations = 10000}) {
    final key = utf8.encode(secret);
    final hmac = Hmac(sha256, base64Decode(salt));
    var h = hmac.convert(key).bytes;
    for (var i = 0; i < iterations; i++) {
      h = hmac.convert([...h, ...key]).bytes;
    }
    return base64Encode(h);
  }

  static bool matches(
    String secret,
    String salt,
    String expected, {
    int iterations = 10000,
  }) {
    final a = hash(secret, salt, iterations: iterations);
    if (a.length != expected.length) return false;
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      d |= a.codeUnitAt(i) ^ expected.codeUnitAt(i);
    }
    return d == 0;
  }
}
