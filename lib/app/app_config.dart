/// Compile-time configuration. Supply values with `--dart-define`; never
/// hardcode them. Unit and widget tests do not need any of these.
abstract final class AppConfig {
  /// Telegram application id from https://my.telegram.org (0 = not set).
  static const int telegramApiId = int.fromEnvironment('CLOUDORA_API_ID');

  /// Telegram application hash. Note: anything compiled into a distributed
  /// client can be extracted, so treat it as an app identifier, not a secret
  /// that protects user data. See docs/TELEGRAM_INTEGRATION.md.
  static String get telegramApiHash {
    const plain = String.fromEnvironment('CLOUDORA_API_HASH');
    if (plain.isNotEmpty) return plain;
    return decodeHash(
      const String.fromEnvironment('CLOUDORA_API_HASH_ENC'),
      const String.fromEnvironment('CLOUDORA_API_HASH_KEY'),
    );
  }

  /// Release builds ship the hash XOR-obfuscated (hex data + hex key) so it is
  /// not a plain string in the binary. Obfuscation only, not protection.
  static String decodeHash(String encHex, String keyHex) {
    if (encHex.isEmpty ||
        encHex.length != keyHex.length ||
        encHex.length.isOdd) {
      return '';
    }
    final out = StringBuffer();
    for (var i = 0; i < encHex.length; i += 2) {
      final a = int.tryParse(encHex.substring(i, i + 2), radix: 16);
      final b = int.tryParse(keyHex.substring(i, i + 2), radix: 16);
      if (a == null || b == null) return '';
      out.writeCharCode(a ^ b);
    }
    return out.toString();
  }

  static const String appVersion = String.fromEnvironment(
    'CLOUDORA_VERSION',
    defaultValue: '0.9.0',
  );

  /// Aethryon Universal Update System: Central Links and Feedback live here.
  /// Only a public address, no secret. Override with
  /// `--dart-define=CLOUDORA_AUS_URL=...`.
  static const String ausBaseUrl = String.fromEnvironment(
    'CLOUDORA_AUS_URL',
    defaultValue: 'https://aus-update-server.anfat-ahmed.workers.dev',
  );
}
