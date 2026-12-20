import 'dart:io';

import 'package:path/path.dart' as p;

import '../../data/io/zip_tool.dart';
import '../../domain/index/index_models.dart';
import 'files_controller.dart';

sealed class ZipExtractResult {
  const ZipExtractResult();
}

final class ZipExtracted extends ZipExtractResult {
  const ZipExtracted(this.path, this.count);
  final String path;
  final int count;
}

final class ZipExtractFailed extends ZipExtractResult {
  const ZipExtractFailed(this.failure);

  /// `null` when the download itself failed.
  final ZipFailure? failure;
}

/// Extract a ZIP from Drive into the download folder, or pack local files into
/// a ZIP and upload it.
class ZipActions {
  ZipActions(
    this.controller, {
    ZipTool tool = const ZipTool(),
    Directory? workDir,
    Future<String> Function()? downloadDirectory,
  }) : _tool = tool,
       _workDir = workDir,
       _downloadDirectory = downloadDirectory;

  final FilesController controller;
  final ZipTool _tool;
  final Directory? _workDir;
  final Future<String> Function()? _downloadDirectory;

  static bool isZipName(String name) => name.toLowerCase().endsWith('.zip');

  static Directory get _defaultDir =>
      Directory('${Directory.systemTemp.path}/cloudora_zip');

  /// Removes zips left over from earlier sessions (call at start-up).
  static Future<void> cleanUpTemp([Directory? dir]) async {
    dir ??= _defaultDir;
    if (!await dir.exists()) return;
    await for (final e in dir.list()) {
      try {
        await e.delete(recursive: true);
      } on Object {
        // Tried again next start.
      }
    }
  }

  Future<ZipExtractResult> extract(FileRecord file) async {
    final handle = await _fetch(file);
    if (handle == null) return const ZipExtractFailed(null);
    try {
      final base =
          await (_downloadDirectory ?? controller.services.downloadDirectory)();
      final stem = p.basenameWithoutExtension(file.name);
      var target = Directory(p.join(base, stem.isEmpty ? 'archive' : stem));
      for (var i = 1; await target.exists(); i++) {
        target = Directory(
          p.join(base, '${stem.isEmpty ? 'archive' : stem} ($i)'),
        );
      }
      final n = await _tool.extract(File(handle.$1), target);
      return ZipExtracted(target.path, n);
    } on ZipException catch (e) {
      return ZipExtractFailed(e.failure);
    } on Object {
      return const ZipExtractFailed(null);
    } finally {
      await handle.$2();
    }
  }

  Future<(String, Future<void> Function())?> _fetch(FileRecord file) async {
    try {
      final preview = await controller.services.previews.fetch(file);
      final path = preview.path;
      if (path == null) return null;
      return (path, preview.release);
    } on Object {
      return null;
    }
  }

  /// Packs [paths] into one zip named [name] and queues it for upload.
  /// Returns how many files went in.
  Future<int> compressAndUpload(List<String> paths, String name) async {
    final dir = _workDir ?? _defaultDir;
    await dir.create(recursive: true);
    final slot = await dir.createTemp('z');
    final out = File('${slot.path}/$name');
    final n = await _tool.compress([
      for (final path in paths)
        if (await File(path).exists()) File(path),
    ], out);
    if (n == 0) return 0;
    await controller.uploadPaths([out.path]);
    return n;
  }
}
