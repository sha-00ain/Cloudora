import 'dart:io';

import '../../data/io/vault_cipher.dart';
import '../../domain/index/index_models.dart';
import '../../domain/preview/file_preview_service.dart';
import 'files_controller.dart';

/// Result of [VaultActions.decrypt].
sealed class VaultDecryptResult {
  const VaultDecryptResult();
}

final class VaultDecrypted extends VaultDecryptResult {
  const VaultDecrypted(this.path);
  final String path;
}

final class VaultDecryptFailed extends VaultDecryptResult {
  const VaultDecryptFailed(this.failure);

  /// `null` when the download itself failed.
  final VaultFailure? failure;
}

/// Encrypt-before-upload and decrypt-after-download, on this device.
class VaultActions {
  VaultActions(
    this.controller, {
    VaultCipher? cipher,
    Directory? workDir,
    Future<String> Function()? downloadDirectory,
  }) : cipher = cipher ?? VaultCipher(),
       _workDir = workDir,
       _downloadDirectory = downloadDirectory;

  final Future<String> Function()? _downloadDirectory;

  final FilesController controller;
  final VaultCipher cipher;
  final Directory? _workDir;

  static Directory get _defaultDir =>
      Directory('${Directory.systemTemp.path}/cloudora_vault');

  Future<Directory> _work() async {
    final dir = _workDir ?? _defaultDir;
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Removes encrypted copies left over from earlier sessions. Call once at
  /// start-up, before any upload of this session exists.
  static Future<void> cleanUpTemp([Directory? dir]) async {
    dir ??= _defaultDir;
    if (!await dir.exists()) return;
    await for (final e in dir.list()) {
      try {
        await e.delete(recursive: true);
      } on Object {
        // Still in use by a running upload; the next start tries again.
      }
    }
  }

  /// Encrypts each file and queues the `.cvault` copy for upload. Returns how
  /// many were queued. The originals are never changed.
  Future<int> encryptAndUpload(List<String> paths, String password) async {
    final dir = await _work();
    final out = <String>[];
    for (final path in paths) {
      final src = File(path);
      if (!await src.exists()) continue;
      final name = src.uri.pathSegments.last;
      // A folder per file keeps two files with the same name apart.
      final slot = await dir.createTemp('v');
      final dst = File('${slot.path}/${VaultCipher.vaultName(name)}');
      await cipher.encryptFile(src, dst, password);
      out.add(dst.path);
    }
    await controller.uploadPaths(out);
    return out.length;
  }

  /// Downloads [file], decrypts it and saves the result in the download folder.
  Future<VaultDecryptResult> decrypt(FileRecord file, String password) async {
    final FilePreview handle;
    try {
      handle = await controller.services.previews.fetch(file);
    } on Object {
      return const VaultDecryptFailed(null);
    }
    try {
      final dir =
          await (_downloadDirectory ?? controller.services.downloadDirectory)();
      final target = await _freeName(dir, VaultCipher.originalName(file.name));
      await cipher.decryptFile(File(handle.path!), File(target), password);
      return VaultDecrypted(target);
    } on VaultException catch (e) {
      return VaultDecryptFailed(e.failure);
    } on Object {
      return const VaultDecryptFailed(null);
    } finally {
      await handle.release();
    }
  }

  static Future<String> _freeName(String dir, String name) async {
    var candidate = '$dir/$name';
    if (!await File(candidate).exists()) return candidate;
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    for (var i = 1; ; i++) {
      candidate = '$dir/$base ($i)$ext';
      if (!await File(candidate).exists()) return candidate;
    }
  }
}
