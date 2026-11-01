import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../home/files_planned_page.dart';
import 'file_picker_port.dart';
import 'share_intake.dart';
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
      );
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
    final intake = AppScope.of(context).shareIntake;
    await controller.start();
    if (intake == null || _disposed) return;
    _shareSub = intake.incoming.listen(controller.uploadPaths);
    final initial = await intake.takeInitial();
    if (initial.isNotEmpty && !_disposed) {
      await controller.uploadPaths(initial);
    }
  }

  @override
  void dispose() {
    _disposed = true;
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
    return FilesPage(controller: controller);
  }
}
