import '../index/index_models.dart';

/// Bytes of one shared file, readable by many downloaders at the same time.
abstract interface class ShareSource {
  int get size;
  String get mime;

  /// Bytes `start..end` (inclusive). Waits for Telegram when they have not
  /// arrived yet. Safe to call from several downloads at once.
  Stream<List<int>> read(int start, int end);

  Future<void> close();
}

/// Opens [ShareSource]s over Telegram (implemented in integrations/).
abstract interface class ShareSourceProvider {
  /// One file, or several records joined in order (`name.part001`, ...).
  Future<ShareSource> openShare(List<FileRecord> parts);

  /// A chat attachment by its TDLib file id.
  Future<ShareSource> openShareFile(
    int fileId, {
    required int size,
    required String mime,
  });
}

/// `name.part001` -> (`name`, 1); null when [name] is not a part name.
(String, int)? splitPartName(String name) {
  final m = RegExp(r'^(.*)\.part(\d{3,})$').firstMatch(name);
  if (m == null) return null;
  return (m.group(1)!, int.parse(m.group(2)!));
}

/// The records that make up [f] as one download: all numbered parts of the
/// same name in the same folder when [f] is a part and they are complete from
/// part 1, else just [f].
List<FileRecord> shareParts(FileRecord f, Iterable<FileRecord> all) {
  final base = splitPartName(f.name);
  if (base == null) return [f];
  final parts = <int, FileRecord>{};
  for (final r in all) {
    if (r.folderId != f.folderId ||
        r.isTrashed ||
        r.state != FileState.present) {
      continue;
    }
    final p = splitPartName(r.name);
    if (p != null && p.$1 == base.$1) parts[p.$2] = r;
  }
  if (parts.isEmpty || !parts.containsKey(1)) return [f];
  final last = parts.keys.reduce((a, b) => a > b ? a : b);
  for (var i = 1; i <= last; i++) {
    if (!parts.containsKey(i)) return [f]; // gap: do not serve a broken file
  }
  return [for (var i = 1; i <= last; i++) parts[i]!];
}
