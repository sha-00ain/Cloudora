/// Parameters TDLib needs at start-up. Built once in the app bootstrap.
final class TdConfig {
  const TdConfig({
    required this.apiId,
    required this.apiHash,
    required this.databaseDirectory,
    required this.filesDirectory,
    required this.languageCode,
    required this.deviceModel,
    required this.systemVersion,
    required this.applicationVersion,
    this.useSecretChats = false,
  });

  /// Application credentials from https://my.telegram.org (not user secrets,
  /// but still not to be committed; see docs/TELEGRAM_INTEGRATION.md).
  final int apiId;
  final String apiHash;

  final String databaseDirectory;
  final String filesDirectory;
  final String languageCode;
  final String deviceModel;
  final String systemVersion;
  final String applicationVersion;

  /// Lets TDLib keep secret-chat keys. Only the full edition (which has chat)
  /// turns this on.
  final bool useSecretChats;

  bool get hasCredentials => apiId > 0 && apiHash.trim().isNotEmpty;
}
