/// What the user chose to back up.
final class BackupConfig {
  const BackupConfig({
    this.enabled = false,
    this.folders = const [],
    this.wifiOnly = false,
    this.windowStartHour,
    this.windowEndHour,
  });

  final bool enabled;

  /// Scheduled scans wait for Wi-Fi or cable.
  final bool wifiOnly;

  /// Scheduled scans run only between these hours (0-23, end exclusive; may
  /// wrap past midnight). Both null = any time. "Back up now" ignores this.
  final int? windowStartHour;
  final int? windowEndHour;

  bool get hasWindow => windowStartHour != null && windowEndHour != null;

  /// Whether a scheduled scan may run at [now].
  bool allowsAt(DateTime now) {
    final s = windowStartHour;
    final e = windowEndHour;
    if (s == null || e == null || s == e) return true;
    final h = now.hour;
    return s < e ? (h >= s && h < e) : (h >= s || h < e);
  }

  /// Absolute paths of local folders (scanned recursively).
  final List<String> folders;

  /// [clearWindow] removes the schedule window.
  BackupConfig copyWith({
    bool? enabled,
    List<String>? folders,
    bool? wifiOnly,
    int? windowStartHour,
    int? windowEndHour,
    bool clearWindow = false,
  }) => BackupConfig(
    enabled: enabled ?? this.enabled,
    folders: folders ?? this.folders,
    wifiOnly: wifiOnly ?? this.wifiOnly,
    windowStartHour: clearWindow
        ? null
        : (windowStartHour ?? this.windowStartHour),
    windowEndHour: clearWindow ? null : (windowEndHour ?? this.windowEndHour),
  );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'folders': folders,
    'wifiOnly': wifiOnly,
    'windowStart': windowStartHour,
    'windowEnd': windowEndHour,
  };

  static int? _hour(Object? v) => v is int && v >= 0 && v <= 23 ? v : null;

  static BackupConfig fromJson(Object? json) {
    if (json is! Map) return const BackupConfig();
    final raw = json['folders'];
    return BackupConfig(
      enabled: json['enabled'] == true,
      folders: raw is List ? raw.whereType<String>().toList() : const [],
      wifiOnly: json['wifiOnly'] == true,
      windowStartHour: _hour(json['windowStart']),
      windowEndHour: _hour(json['windowEnd']),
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
