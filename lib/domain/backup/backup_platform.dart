/// A ready-made folder offered in the backup screen.
final class BackupPreset {
  const BackupPreset(this.id, this.path);

  /// `camera` or `pictures` (the screen shows a translated name).
  final String id;
  final String path;
}

/// What differs per operating system.
abstract interface class BackupPlatform {
  /// Ready-made folders that exist on this device (e.g. the camera folder).
  Future<List<BackupPreset>> presets();

  /// Asks for permission to read photos and videos. `true` when granted (or
  /// not needed).
  Future<bool> requestMediaAccess();

  /// Lets the user pick any folder; `null` when cancelled.
  Future<String?> pickFolder();
}
