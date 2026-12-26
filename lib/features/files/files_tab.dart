import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../data/io/background_keeper.dart';
import '../../data/io/network_watcher.dart';
import '../settings/settings_controller.dart';
import '../../domain/backup/backup_service.dart';
import '../../domain/security/proxy_auto_switch.dart';
import '../backup/backup_hub.dart';
import '../backup/backup_page.dart';
import '../backup/backup_runner.dart';
import '../home/files_planned_page.dart';
import 'files_controller.dart';
import 'files_page.dart';
import 'files_services.dart';

/// Builds the file services for the signed-in session, then shows the Files
/// page. Without a factory (tests, or a build without file support) it shows
/// the honest placeholder.
class FilesTab extends StatefulWidget {
  const FilesTab({super.key});

  @override
  State<FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends State<FilesTab> {
  FilesServices? _services;
  FilesController? _controller;
  Object? _error;
  var _started = false;
  var _disposed = false;
  StreamSubscription<List<String>>? _shareSub;
  BackupRunner? _backup;
  BackupHub? _hub;
  ProxyAutoSwitcher? _proxySwitch;
  StreamSubscription<List<String>>? _inboxSub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final factory = AppScope.of(context).filesFactory;
    if (factory == null) return;
    unawaited(_init(factory));
  }

  Future<void> _init(FilesServicesFactory factory) async {
    try {
      final services = await factory();
      if (_disposed) {
        await services.dispose();
        return;
      }
      if (!mounted) {
        await services.dispose();
        return;
      }
      final controller = FilesController(
        services: services,
        picker: AppScope.of(context).filePicker,
        homeEnabled: true,
      );
      final settings = AppScope.of(context).settings;
      controller.hidden = settings.vaultDrive;
      _settings = settings;
      settings.addListener(_onSettings);
      setState(() {
        _services = services;
        _controller = controller;
      });
      unawaited(_listenForShares(controller));
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Starts the controller, then sends files shared from other Android apps
  /// into the current folder (at most one initial batch plus later ones).
  Future<void> _listenForShares(FilesController controller) async {
    final scope = AppScope.of(context);
    final intake = scope.shareIntake;
    await controller.start();
    if (_disposed) return;
    _inboxSub = scope.driveInbox?.incoming.listen(
      (paths) =>
          unawaited(controller.uploadPathsToFolder(paths, const ['From chat'])),
    );
    _hub = scope.backupHub;
    scope.backupHub?.drive.value = controller;
    await _startBackup(scope);
    _startProxySwitch(scope);
    if (intake == null || _disposed) return;
    _shareSub = intake.incoming.listen(controller.uploadPaths);
    final initial = await intake.takeInitial();
    if (initial.isNotEmpty && !_disposed) {
      await controller.uploadPaths(initial);
    }
  }

  void _startProxySwitch(AppScope scope) {
    final factory = scope.securityFactory;
    final monitor = _services?.connection;
    if (factory == null || monitor == null || _disposed) return;
    _proxySwitch = ProxyAutoSwitcher(
      monitor: monitor,
      gateway: factory(),
      enabled: () => scope.settings.autoSwitchProxy,
    )..start();
  }

  Future<void> _startBackup(AppScope scope) async {
    final store = scope.backupStore;
    final platform = scope.backupPlatform;
    final services = _services;
    if (store == null || platform == null || services == null) return;
    final background = scope.settings.flag('backup.background', fallback: true);
    final runner = BackupRunner(
      store: store,
      platform: platform,
      onUnmetered: ConnectivityNetworkWatcher().onUnmetered,
      keepAlive: Platform.isAndroid && background
          ? (on) => BackgroundKeeper.androidService(on, 'Cloudora backup')
          : null,
      service: BackupService(
        store: store,
        ensureFolder: services.folders.ensurePath,
        enqueue: (path, folderId) async {
          await services.transfers.enqueueUpload(path, folderId: folderId);
        },
      ),
    );
    await runner.start();
    if (_disposed) {
      runner.dispose();
      return;
    }
    _hub = scope.backupHub;
    _hub?.value = runner;
    setState(() => _backup = runner);
  }

  SettingsController? _settings;

  void _onSettings() => _controller?.setHidden(_settings!.vaultDrive);

  @override
  void dispose() {
    _disposed = true;
    _settings?.removeListener(_onSettings);
    final hub = _hub;
    final runner = _backup;
    final driveHub = hub?.drive;
    final ctl = _controller;
    if (driveHub != null && driveHub.value == ctl) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => driveHub.value = null,
      );
    }
    if (hub != null && hub.value == runner) {
      WidgetsBinding.instance.addPostFrameCallback((_) => hub.value = null);
    }
    runner?.dispose();
    _proxySwitch?.dispose();
    unawaited(_inboxSub?.cancel());
    unawaited(_shareSub?.cancel());
    _controller?.dispose();
    unawaited(_services?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (AppScope.of(context).filesFactory == null || _error != null) {
      return const FilesPlannedPage();
    }
    if (controller == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final backup = _backup;
    return FilesPage(
      controller: controller,
      onBackup: backup == null
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BackupPage(runner: backup),
              ),
            ),
    );
  }
}
