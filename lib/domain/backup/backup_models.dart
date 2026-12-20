/// What the user chose to back up.
final class BackupConfig {
  const BackupConfig({this.enabled = false, this.folders = const []});

  final bool enabled;

  /// Absolute paths of local folders (scanned recursively).
  final List<String> folders;

  BackupConfig copyWith({bool? enabled, List<String>? folders}) =>
      BackupConfig(
        enabled: enabled ?? this.enabled,
        folders: folders ?? this.folders,
      );

  Map<String, Object?> toJson() => {'enabled': enabled, 'folders': folders};

  static BackupConfig fromJson(Object? json) {
    if (json is! Map) return const BackupConfig();
    final raw = json['folders'];
    return BackupConfig(
      enabled: json['enabled'] == true,
      folders: raw is List ? raw.whereType<String>().toList() : const [],
    );
  }
}

/// Outcome of one scan.
final class BackupReport {
  const BackupReport({
    this.queued = 0,
    this.alreadyDone = 0,
    this.failed = 0,
    this.missingFolders = 0,
    this.finishedAt,
  });

  static const idle = BackupReport();

  /// Files handed to the upload queue by this scan.
  final int queued;
  final int alreadyDone;
  final int failed;

  /// Configured folders that do not exist (or cannot be read) any more.
  final int missingFolders;
  final DateTime? finishedAt;
}

/// Persistence of the backup settings and of what was already queued.
abstract interface class BackupStore {
  Future<BackupConfig> loadConfig();
  Future<void> saveConfig(BackupConfig config);

  /// Keys (`path|size|modified`) of files that were already queued.
  Future<Set<String>> loadDone();
  Future<void> addDone(Iterable<String> keys);

  /// Forgets the history, so everything is queued again on the next scan.
  Future<void> clearDone();
}
