/// Which Cloudora is being built. Chosen at build time with
/// `--dart-define=CLOUDORA_EDITION=drive|full` (see docs/EDITIONS.md).
///
/// * [drive]: the file-storage app only. Small and fast.
/// * [full]: Drive plus a Telegram chat client (not built yet).
enum AppEdition {
  drive('Cloudora Drive'),
  full('Cloudora');

  const AppEdition(this.title);

  /// Name shown in the window / task switcher.
  final String title;

  static const String _raw = String.fromEnvironment(
    'CLOUDORA_EDITION',
    defaultValue: 'drive',
  );

  static AppEdition get current => _raw == 'full' ? full : drive;

  /// Whether the Telegram chat section exists in this build.
  bool get hasChat => this == full;
}
