import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

enum ZipFailure { tooLarge, tooManyFiles, notZip, unsafe }

class ZipException implements Exception {
  const ZipException(this.failure);
  final ZipFailure failure;

  @override
  String toString() => 'ZipException($failure)';
}

/// ZIP files on this device. The whole archive is held in memory, so size
/// limits keep a 4 GB phone or PC safe; RAR and 7z are not supported.
class ZipTool {
  const ZipTool({
    this.maxArchiveBytes = 200 * 1024 * 1024,
    this.maxTotalBytes = 1024 * 1024 * 1024,
    this.maxEntries = 10000,
  });

  /// Largest zip file read or written.
  final int maxArchiveBytes;

  /// Largest total size of the extracted files (guards against zip bombs).
  final int maxTotalBytes;
  final int maxEntries;

  /// The safe relative path for an entry name, or null when the name could
  /// escape the target folder ("zip slip"): absolute paths, drive letters,
  /// `..` segments.
  static String? safeRelative(String name) {
    final n = name.replaceAll('\\', '/');
    if (n.isEmpty || n.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(n)) {
      return null;
    }
    final parts = <String>[];
    for (final seg in n.split('/')) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') return null;
      if (seg.contains(RegExp(r'[\x00-\x1f:*?"<>|]'))) return null;
      parts.add(seg);
    }
    return parts.isEmpty ? null : parts.join('/');
  }

  /// Extracts [zip] into [target] (created). Entries with unsafe names make
  /// the whole extraction fail before anything is written. Returns the number
  /// of files written.
  Future<int> extract(File zip, Directory target) async {
    if (await zip.length() > maxArchiveBytes) {
      throw const ZipException(ZipFailure.tooLarge);
    }
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(await zip.readAsBytes());
    } on Object {
      throw const ZipException(ZipFailure.notZip);
    }
    if (archive.files.length > maxEntries) {
      throw const ZipException(ZipFailure.tooManyFiles);
    }
    var total = 0;
    final plan = <(String, ArchiveFile)>[];
    for (final f in archive.files) {
      final rel = safeRelative(f.name);
      if (rel == null) {
        // A folder entry such as "dir/" is fine; anything else is not.
        if (!f.isFile && f.name.isNotEmpty && !f.name.contains('..')) continue;
        throw const ZipException(ZipFailure.unsafe);
      }
      if (!f.isFile) continue;
      total += f.size;
      if (total > maxTotalBytes) throw const ZipException(ZipFailure.tooLarge);
      plan.add((rel, f));
    }
    await target.create(recursive: true);
    var written = 0;
    for (final (rel, f) in plan) {
      final out = File(p.joinAll([target.path, ...rel.split('/')]));
      await out.parent.create(recursive: true);
      await out.writeAsBytes(f.content as List<int>);
      written++;
    }
    return written;
  }

  /// Packs [files] (top level, by file name) into [out].
  Future<int> compress(List<File> files, File out) async {
    final archive = Archive();
    var total = 0;
    final used = <String>{};
    for (final f in files) {
      final size = await f.length();
      total += size;
      if (total > maxArchiveBytes) {
        throw const ZipException(ZipFailure.tooLarge);
      }
      var name = p.basename(f.path);
      for (var i = 1; !used.add(name); i++) {
        final ext = p.extension(f.path);
        name = '${p.basenameWithoutExtension(f.path)} ($i)$ext';
      }
      final bytes = await f.readAsBytes();
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }
    final data = ZipEncoder().encode(archive);
    if (data == null) throw const ZipException(ZipFailure.notZip);
    await out.writeAsBytes(data);
    return archive.files.length;
  }
}
