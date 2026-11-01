import 'dart:io';

import 'package:path/path.dart' as p;

import '../../domain/index/entry_names.dart';
import '../../domain/transfers/transfer_models.dart';
import '../../domain/transfers/transfer_ports.dart';

/// Turns a virtual file name into one every supported OS accepts on disk.
///
/// Replaces characters Windows forbids, trailing dots/spaces, and device names
/// such as `CON` or `NUL`. Never returns an empty string.
String safeDiskName(String name) {
  var out = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_');
  out = out.replaceAll(RegExp(r'[. ]+$'), '');
  if (out.isEmpty) out = 'file';
  final stem = out.contains('.') ? out.substring(0, out.indexOf('.')) : out;
  const reserved = {
    'con', 'prn', 'aux', 'nul', //
    'com1', 'com2', 'com3', 'com4', 'com5', 'com6', 'com7', 'com8', 'com9',
    'lpt1', 'lpt2', 'lpt3', 'lpt4', 'lpt5', 'lpt6', 'lpt7', 'lpt8', 'lpt9',
  };
  if (reserved.contains(stem.toLowerCase())) out = '_$out';
  return out.length > maxEntryNameLength
      ? out.substring(out.length - maxEntryNameLength)
      : out;
}

/// [LocalFileSystem] over `dart:io`.
class IoLocalFileSystem implements LocalFileSystem {
  const IoLocalFileSystem();

  @override
  Future<bool> exists(String path) => File(path).exists();

  @override
  Future<int> length(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return -1;
      return await file.length();
    } on FileSystemException {
      return -1;
    }
  }

  @override
  Future<void> copy(String from, String to) async {
    try {
      await File(from).copy(to);
    } on FileSystemException catch (e) {
      throw TransferFailure(
        TransferFailureKind.storage,
        e.osError?.message ?? e.message,
      );
    }
  }

  @override
  Future<void> rename(String from, String to) async {
    try {
      await File(from).rename(to);
    } on FileSystemException catch (e) {
      throw TransferFailure(
        TransferFailureKind.storage,
        e.osError?.message ?? e.message,
      );
    }
  }

  @override
  Future<void> delete(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> ensureParent(String path) async {
    try {
      await Directory(p.dirname(path)).create(recursive: true);
    } on FileSystemException catch (e) {
      throw TransferFailure(
        TransferFailureKind.storage,
        e.osError?.message ?? e.message,
      );
    }
  }

  @override
  Future<String> uniquePath(String directory, String fileName) async {
    final safe = safeDiskName(fileName);
    final name = uniqueName(safe, (candidate) {
      final full = p.join(directory, candidate);
      return File(full).existsSync() ||
          File('$full.part').existsSync() ||
          Directory(full).existsSync();
    });
    return p.join(directory, name);
  }
}
