import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../domain/backup/backup_models.dart';
import '../../domain/backup/backup_platform.dart';
import '../../domain/backup/backup_service.dart';

/// Runs [BackupService] while the app is open: when it starts, when it comes
/// back to the foreground, every ten minutes and on demand. (Android does not
/// let an ordinary app watch folders in the background, so nothing runs while
/// Cloudora is closed; see docs/BACKUP.md.)
class BackupRunner extends ChangeNotifier with WidgetsBindingObserver {
  BackupRunner({
    required this.store,
    required this.platform,
    required this.service,
    this.interval = const Duration(minutes: 10),
    this.keepAlive,
    this.onUnmetered,
    this.clock = DateTime.now,
  });

  /// Whether the device is on Wi-Fi or cable; null = cannot tell (never blocks).
  final Future<bool> Function()? onUnmetered;
  final DateTime Function() clock;

  final BackupStore store;
  final BackupPlatform platform;
  final BackupService service;
  final Duration interval;

  /// Keeps the app running in the background while backup is on (Android
  /// foreground service). Null = not offered.
  final Future<void> Function(bool on)? keepAlive;

  BackupConfig config = const BackupConfig();
  BackupReport last = BackupReport.idle;
  List<BackupPreset> presets = const [];
  bool running = false;
  bool permissionDenied = false;
  Timer? _timer;
  var _disposed = false;

  Future<void> start() async {
    config = await store.loadConfig();
    presets = await platform.presets();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(interval, (_) => unawaited(runNow()));
    _notify();
    unawaited(keepAlive?.call(config.enabled));
    unawaited(runNow());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(runNow());
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> setEnabled(bool on) async {
    if (on && presets.isNotEmpty) {
      permissionDenied = !await platform.requestMediaAccess();
    }
    config = config.copyWith(enabled: on);
    await store.saveConfig(config);
    _notify();
    unawaited(keepAlive?.call(on));
    if (on) unawaited(runNow());
  }

  Future<void> addFolder(String path) async {
    if (config.folders.contains(path)) return;
    config = config.copyWith(folders: [...config.folders, path]);
    await store.saveConfig(config);
    _notify();
    if (config.enabled) unawaited(runNow());
  }

  Future<void> removeFolder(String path) async {
    config = config.copyWith(
      folders: [
        for (final f in config.folders)
          if (f != path) f,
      ],
    );
    await store.saveConfig(config);
    _notify();
  }

  Future<void> setWifiOnly(bool on) async {
    config = config.copyWith(wifiOnly: on);
    await store.saveConfig(config);
    _notify();
  }

  /// Scheduled scans only run between [startHour] and [endHour]; null clears it.
  Future<void> setWindow(int? startHour, int? endHour) async {
    config = startHour == null || endHour == null
        ? config.copyWith(clearWindow: true)
        : config.copyWith(windowStartHour: startHour, windowEndHour: endHour);
    await store.saveConfig(config);
    _notify();
    if (config.enabled) unawaited(runNow());
  }

  Future<void> forgetHistory() async {
    await store.clearDone();
    last = BackupReport.idle;
    _notify();
    if (config.enabled) unawaited(runNow());
  }

  /// [force] (the "Back up now" button) ignores the schedule window and the
  /// Wi-Fi-only rule.
  Future<void> runNow({bool force = false}) async {
    if (running || _disposed || !config.enabled) return;
    if (!force) {
      if (!config.allowsAt(clock())) return;
      if (config.wifiOnly) {
        final check = onUnmetered;
        if (check != null && !await check()) return;
      }
    }
    running = true;
    _notify();
    try {
      last = await service.scan();
    } on Object {
      last = BackupReport(failed: 1, finishedAt: DateTime.now());
    } finally {
      running = false;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(keepAlive?.call(false));
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
