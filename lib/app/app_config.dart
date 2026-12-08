/// Compile-time configuration. Supply values with `--dart-define`; never
/// hardcode them. Unit and widget tests do not need any of these.
abstract final class AppConfig {
  /// Telegram application id from https://my.telegram.org (0 = not set).
  static const int telegramApiId = int.fromEnvironment('CLOUDORA_API_ID');

  /// Telegram application hash. Note: anything compiled into a distributed
  /// client can be extracted, so treat it as an app identifier, not a secret
  /// that protects user data. See docs/TELEGRAM_INTEGRATION.md.
  static const String telegramApiHash = String.fromEnvironment(
    'CLOUDORA_API_HASH',
  );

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
