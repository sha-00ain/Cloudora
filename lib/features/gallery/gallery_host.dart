import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/index/file_categories.dart';
import '../../domain/index/file_query.dart';
import '../../domain/index/index_models.dart';
import '../../l10n/app_localizations.dart';
import '../backup/backup_hub.dart';
import '../backup/backup_runner.dart';
import '../files/files_controller.dart';
import '../settings/settings_controller.dart';
import 'gallery_controller.dart';

/// The pieces every Photos screen shares: one scan of the device, one
/// backup runner and the Drive controller (for cloud-only items).
final class GalleryBundle {
  GalleryBundle._(this.controller, this.runner, this.drive);

  final GalleryController controller;
  final BackupRunner runner;
  final FilesController drive;

  /// Turns automatic backup on or off; on first use it picks the folders.
  Future<void> setAutoBackup(BuildContext context, {required bool on}) async {
    final scope = AppScope.of(context);
    if (on && runner.config.folders.isEmpty) {
      final roots = runner.presets.isNotEmpty
          ? [for (final p in runner.presets) p.path]
          : [
              for (final r in scope.mediaScanner!.roots)
                if (Directory(r).existsSync()) r,
            ];
      for (final r in roots) {
        await runner.addFolder(r);
      }
    }
    await runner.setEnabled(on);
    await controller.refresh();
  }
}

/// Creates the [GalleryBundle] once Drive and the backup runner exist and
/// shares it with everything below; descendants get null while it loads.
class GalleryHost extends StatefulWidget {
  const GalleryHost({required this.child, super.key});

  final Widget child;

  /// The shared bundle, or null while it is loading (or unavailable).
  static GalleryBundle? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Scope>()?.bundle;

  /// Whether a host is above [context].
  static bool exists(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_Scope>() != null;

  @override
  State<GalleryHost> createState() => _GalleryHostState();
}

class _Scope extends InheritedWidget {
  const _Scope({required this.bundle, required super.child});

  final GalleryBundle? bundle;

  @override
  bool updateShouldNotify(_Scope old) => old.bundle != bundle;
}

class _GalleryHostState extends State<GalleryHost> {
  GalleryBundle? _bundle;
  BackupHub? _hub;
  SettingsController? _settings;
  var _wasRunning = false;

  void _onSettings() => _bundle?.controller.setHidden(_settings!.vaultGallery);

  void _onRunner() {
    final r = _bundle?.runner;
    if (r == null) return;
    if (_wasRunning && !r.running) unawaited(_bundle?.controller.refresh());
    _wasRunning = r.running;
  }

  void _drop() {
    final b = _bundle;
    if (b == null) return;
    b.runner.removeListener(_onRunner);
    b.controller.dispose();
    _bundle = null;
  }

  Future<List<FileRecord>> _loadCloud(FilesController drive) async {
    final files = drive.services.files;
    final images = await files.query(
      const FileQuery(
        anyFolder: true,
        category: FileCategory.image,
        limit: 5000,
      ),
    );
    final videos = await files.query(
      const FileQuery(
        anyFolder: true,
        category: FileCategory.video,
        limit: 5000,
      ),
    );
    return [...images, ...videos];
  }

  void _sync() {
    if (!mounted) return;
    final scope = AppScope.of(context);
    final runner = _hub?.value;
    final drive = _hub?.drive.value;
    final ready =
        runner != null &&
        drive != null &&
        scope.mediaScanner != null &&
        scope.galleryPrefs != null;
    if (!ready) {
      if (_bundle != null) setState(_drop);
      return;
    }
    if (_bundle?.runner == runner && _bundle?.drive == drive) return;
    setState(() {
      _drop();
      final c = GalleryController(
        scanner: scope.mediaScanner!,
        store: runner.store,
        service: runner.service,
        prefs: scope.galleryPrefs!,
        loadCloud: () => _loadCloud(drive),
      );
      c.setHidden(scope.settings.vaultGallery);
      unawaited(c.refresh());
      runner.addListener(_onRunner);
      _wasRunning = runner.running;
      _bundle = GalleryBundle._(c, runner, drive);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.of(context);
    if (_settings != scope.settings) {
      _settings?.removeListener(_onSettings);
      _settings = scope.settings..addListener(_onSettings);
    }
    final hub = scope.backupHub;
    if (hub != _hub) {
      _hub?.removeListener(_sync);
      _hub?.drive.removeListener(_sync);
      _hub = hub;
      hub?.addListener(_sync);
      hub?.drive.addListener(_sync);
    }
    _sync();
  }

  @override
  void dispose() {
    _hub?.removeListener(_sync);
    _hub?.drive.removeListener(_sync);
    _settings?.removeListener(_onSettings);
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _Scope(bundle: _bundle, child: widget.child);
}

/// "Loading…" while the bundle is not ready.
class GalleryLoading extends StatelessWidget {
  const GalleryLoading({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(l.galleryLoading),
        ],
      ),
    );
  }
}
