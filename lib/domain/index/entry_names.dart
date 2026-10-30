import 'index_exceptions.dart';

/// Validation and helpers for the names of virtual folders and files.
///
/// Virtual names are stored in SQLite and in message captions, so they only
/// have to avoid the path separators used by the caption codec. Turning a name
/// into a legal on-disk file name is a download-time concern (Phase 3).
const int maxEntryNameLength = 255;

/// Trims [raw] and returns it, or throws [InvalidNameException].
String validateEntryName(String raw) {
  final name = raw.trim();
  if (name.isEmpty) throw const InvalidNameException('Name is empty.');
  if (name.length > maxEntryNameLength) {
    throw const InvalidNameException('Name is too long.');
  }
  if (name == '.' || name == '..') {
    throw const InvalidNameException('Name is reserved.');
  }
  for (final unit in name.codeUnits) {
    if (unit < 0x20 || unit == 0x7f || unit == 0x2f || unit == 0x5c) {
      throw const InvalidNameException(
        'Name contains a control character, "/" or "\\".',
      );
    }
  }
  return name;
}

/// Returns [name], or `name (2)`, `name (3)`, ... (before the extension) until
/// [isTaken] is false. Comparison policy belongs to [isTaken].
String uniqueName(String name, bool Function(String candidate) isTaken) {
  if (!isTaken(name)) return name;
  final dot = name.lastIndexOf('.');
  final hasExt = dot > 0 && dot < name.length - 1;
  final stem = hasExt ? name.substring(0, dot) : name;
  final ext = hasExt ? name.substring(dot) : '';
  for (var i = 2; i < 10000; i++) {
    final candidate = _fit('$stem ($i)', ext);
    if (!isTaken(candidate)) return candidate;
  }
  throw const NameConflictException('Could not find a free name.');
}

String _fit(String stem, String ext) {
  final room = maxEntryNameLength - ext.length;
  final s = stem.length > room ? stem.substring(stem.length - room) : stem;
  return '$s$ext';
}

/// Splits `/Docs/Work` into `['Docs', 'Work']`. Returns `null` when the path
/// is not absolute or any segment is invalid. `/` is the root (empty list).
List<String>? splitFolderPath(String path) {
  if (!path.startsWith('/')) return null;
  final raw = path.split('/').where((s) => s.isNotEmpty);
  final result = <String>[];
  for (final s in raw) {
    try {
      result.add(validateEntryName(s));
    } on InvalidNameException {
      return null;
    }
  }
  return result;
}

String joinFolderPath(List<String> segments) =>
    segments.isEmpty ? '/' : '/${segments.join('/')}';
