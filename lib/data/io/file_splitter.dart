import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

/// Telegram refuses uploads above 2 GB for regular accounts. Bigger files are
/// uploaded as numbered parts (`name.part001`, `name.part002`, …) of at most
/// this size, and can be joined again with [joinParts].
const int maxPartBytes = 1900 * 1024 * 1024;

const int _chunk = 8 * 1024 * 1024;

/// Name of part number [index] (0-based) of the file [name].
String partName(String name, int index) =>
    '$name.part${(index + 1).toString().padLeft(3, '0')}';

/// Splits [path] into parts of at most [partBytes] inside a fresh temporary
/// directory and returns the part paths in order. Files that fit in one part
/// are returned unchanged. The file is streamed, never loaded into memory.
Future<List<String>> splitFile(
  String path, {
  int partBytes = maxPartBytes,
}) async {
  final file = File(path);
  final size = await file.length();
  if (size <= partBytes) return [path];
  final dir = await Directory.systemTemp.createTemp('cloudora_split_');
  final name = p.basename(path);
  final reader = await file.open();
  final parts = <String>[];
  try {
    var offset = 0;
    var index = 0;
    while (offset < size) {
      final target = p.join(dir.path, partName(name, index));
      final sink = File(target).openWrite();
      try {
        final end = math.min(offset + partBytes, size);
        while (offset < end) {
          final n = math.min(_chunk, end - offset);
          final bytes = await reader.read(n);
          if (bytes.isEmpty) break;
          sink.add(bytes);
          offset += bytes.length;
        }
      } finally {
        await sink.close();
      }
      parts.add(target);
      index++;
    }
  } finally {
    await reader.close();
  }
  return parts;
}

/// Joins [parts] (in the given order) into [output].
Future<void> joinParts(List<String> parts, String output) async {
  final sink = File(output).openWrite();
  try {
    for (final part in parts) {
      await sink.addStream(File(part).openRead());
    }
  } finally {
    await sink.close();
  }
}

/// Replaces every file above [maxPartBytes] by its parts.
Future<List<String>> splitHugeFiles(List<String> paths) async {
  final out = <String>[];
  for (final path in paths) {
    try {
      out.addAll(await splitFile(path));
    } on FileSystemException {
      out.add(path); // Let the normal upload report the unreadable file.
    }
  }
  return out;
}

final _partPattern = RegExp(r'^(.*)\.part(\d{3,})$');

/// Works out how to join the picked files: the parts in order and the path of
/// the joined file (next to the first part). `null` when the files are not
/// consecutive parts (`.part001`, `.part002`, …) of one file.
({List<String> ordered, String output})? planJoin(List<String> paths) {
  if (paths.length < 2) return null;
  final found = <int, String>{};
  String? base;
  String? dir;
  for (final path in paths) {
    final m = _partPattern.firstMatch(p.basename(path));
    if (m == null) return null;
    final name = m.group(1)!;
    if (base != null && base != name) return null;
    base = name;
    dir ??= p.dirname(path);
    final n = int.parse(m.group(2)!);
    if (found.containsKey(n)) return null;
    found[n] = path;
  }
  final numbers = found.keys.toList()..sort();
  for (var i = 0; i < numbers.length; i++) {
    if (numbers[i] != i + 1) return null;
  }
  return (
    ordered: [for (final n in numbers) found[n]!],
    output: p.join(dir!, base!),
  );
}
