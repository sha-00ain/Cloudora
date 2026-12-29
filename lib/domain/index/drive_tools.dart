import 'entry_names.dart';
import 'file_categories.dart';
import 'index_exceptions.dart';
import 'index_models.dart';

// ---------------------------------------------------------------- duplicates

/// Files that look like copies of each other: same name and same size.
///
/// This is a heuristic: contents are not compared, because that would mean
/// downloading every file. The oldest copy is the one to keep.
final class DuplicateGroup {
  const DuplicateGroup({
    required this.name,
    required this.size,
    required this.files,
  });

  final String name;
  final int size;

  /// Oldest first; `files.first` is the suggested keeper.
  final List<FileRecord> files;

  FileRecord get keeper => files.first;
  List<FileRecord> get extras => files.sublist(1);

  /// Bytes that would be freed by dropping the extras.
  int get wastedBytes => size * (files.length - 1);
}

abstract final class DriveTools {
  /// Groups present, non-trashed files by name (case-insensitive) and size.
  /// Biggest waste first.
  static List<DuplicateGroup> findDuplicates(Iterable<FileRecord> files) {
    final buckets = <String, List<FileRecord>>{};
    for (final f in files) {
      if (f.isTrashed || f.state != FileState.present || f.size <= 0) continue;
      buckets.putIfAbsent('${f.name.toLowerCase()}|${f.size}', () => []).add(f);
    }
    final groups = <DuplicateGroup>[
      for (final b in buckets.values)
        if (b.length > 1)
          DuplicateGroup(
            name: b.first.name,
            size: b.first.size,
            files: [...b]..sort((a, c) => a.createdAt.compareTo(c.createdAt)),
          ),
    ]..sort((a, b) => b.wastedBytes.compareTo(a.wastedBytes));
    return groups;
  }
}

// -------------------------------------------------------------- bulk rename

sealed class RenameRule {
  const RenameRule();

  /// The new name for [file]; [index] is its position (0-based) in the batch.
  String apply(String name, int index);
}

/// Replaces [find] with [replacement] in the name (extension included).
final class ReplaceRule extends RenameRule {
  const ReplaceRule(this.find, this.replacement, {this.caseSensitive = false});

  final String find;
  final String replacement;
  final bool caseSensitive;

  @override
  String apply(String name, int index) {
    if (find.isEmpty) return name;
    return name.replaceAll(
      RegExp(RegExp.escape(find), caseSensitive: caseSensitive),
      replacement,
    );
  }
}

/// Adds text before and/or after the name, keeping the extension last.
final class AffixRule extends RenameRule {
  const AffixRule({this.prefix = '', this.suffix = ''});

  final String prefix;
  final String suffix;

  @override
  String apply(String name, int index) {
    final dot = name.lastIndexOf('.');
    final hasExt = dot > 0 && dot < name.length - 1;
    final stem = hasExt ? name.substring(0, dot) : name;
    final ext = hasExt ? name.substring(dot) : '';
    return '$prefix$stem$suffix$ext';
  }
}

/// `Holiday 001.jpg`, `Holiday 002.jpg`... The extension is kept.
final class SequenceRule extends RenameRule {
  const SequenceRule(this.base, {this.start = 1, this.digits = 3});

  final String base;
  final int start;
  final int digits;

  @override
  String apply(String name, int index) {
    final dot = name.lastIndexOf('.');
    final ext = (dot > 0 && dot < name.length - 1) ? name.substring(dot) : '';
    final n = (start + index).toString().padLeft(digits, '0');
    return '${base.trim()} $n$ext';
  }
}

enum RenameStatus { ok, unchanged, invalid, conflict }

final class RenamePreview {
  const RenamePreview(this.file, this.newName, this.status);

  final FileRecord file;
  final String newName;
  final RenameStatus status;

  bool get willRename => status == RenameStatus.ok;
}

abstract final class BulkRenamer {
  /// Previews [rule] on [files] in the given order.
  ///
  /// [others] are the other files that share a folder with them (for the
  /// "name already used" check). A name is a conflict when another file in
  /// the same folder has it, or two files in the batch would get the same
  /// name. Comparison ignores case.
  static List<RenamePreview> preview(
    List<FileRecord> files,
    RenameRule rule, {
    Iterable<FileRecord> others = const [],
  }) {
    final batchIds = {for (final f in files) f.id};
    // folder -> names taken by files that are NOT being renamed.
    final taken = <String?, Set<String>>{};
    for (final o in others) {
      if (batchIds.contains(o.id) || o.isTrashed) continue;
      taken.putIfAbsent(o.folderId, () => {}).add(o.name.toLowerCase());
    }

    // First pass: compute valid new names.
    final names = <String?>[];
    for (var i = 0; i < files.length; i++) {
      final raw = rule.apply(files[i].name, i);
      try {
        names.add(validateEntryName(raw));
      } on InvalidNameException {
        names.add(null);
      }
    }

    // Count how often each (folder, name) will exist after renaming.
    final uses = <String, int>{};
    String keyOf(int i, String name) =>
        '${files[i].folderId}|${name.toLowerCase()}';
    for (var i = 0; i < files.length; i++) {
      final n = names[i];
      if (n != null) uses.update(keyOf(i, n), (v) => v + 1, ifAbsent: () => 1);
    }

    final result = <RenamePreview>[];
    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      final n = names[i];
      if (n == null) {
        result.add(RenamePreview(file, file.name, RenameStatus.invalid));
        continue;
      }
      if (n == file.name) {
        result.add(RenamePreview(file, n, RenameStatus.unchanged));
        continue;
      }
      final inFolder = taken[file.folderId];
      final usedByOther =
          inFolder != null && inFolder.contains(n.toLowerCase());
      final usedInBatch = (uses[keyOf(i, n)] ?? 0) > 1;
      result.add(
        RenamePreview(
          file,
          n,
          usedByOther || usedInBatch ? RenameStatus.conflict : RenameStatus.ok,
        ),
      );
    }
    return result;
  }
}

// ---------------------------------------------------------------- analytics

final class CategoryUsage {
  const CategoryUsage(this.category, this.count, this.bytes);
  final FileCategory category;
  final int count;
  final int bytes;
}

final class FolderUsage {
  const FolderUsage(this.folderId, this.name, this.count, this.bytes);

  /// `null` is the root.
  final String? folderId;
  final String name;
  final int count;
  final int bytes;
}

/// What the Drive holds, worked out from the local index (no network).
final class DriveAnalytics {
  const DriveAnalytics({
    required this.totalFiles,
    required this.totalBytes,
    required this.byCategory,
    required this.byFolder,
    required this.largest,
    required this.trashedBytes,
    required this.trashedFiles,
  });

  final int totalFiles;
  final int totalBytes;

  /// Biggest first; categories with no files are left out.
  final List<CategoryUsage> byCategory;

  /// Biggest first (the root is shown as an empty-id entry named by the
  /// caller's [rootName]).
  final List<FolderUsage> byFolder;
  final List<FileRecord> largest;
  final int trashedFiles;
  final int trashedBytes;

  static DriveAnalytics compute(
    Iterable<FileRecord> files,
    Iterable<Folder> folders, {
    String rootName = '/',
    int largestCount = 10,
    int folderCount = 8,
  }) {
    final names = {for (final f in folders) f.id: f.name};
    final cat = <FileCategory, (int, int)>{};
    final fol = <String?, (int, int)>{};
    final live = <FileRecord>[];
    var total = 0;
    var bytes = 0;
    var tFiles = 0;
    var tBytes = 0;
    for (final f in files) {
      if (f.isTrashed) {
        tFiles++;
        tBytes += f.size;
        continue;
      }
      if (f.state != FileState.present) continue;
      live.add(f);
      total++;
      bytes += f.size;
      final c = categoryOf(f.name, f.mimeType);
      final cv = cat[c] ?? (0, 0);
      cat[c] = (cv.$1 + 1, cv.$2 + f.size);
      final fv = fol[f.folderId] ?? (0, 0);
      fol[f.folderId] = (fv.$1 + 1, fv.$2 + f.size);
    }
    live.sort((a, b) => b.size.compareTo(a.size));
    return DriveAnalytics(
      totalFiles: total,
      totalBytes: bytes,
      byCategory: [
        for (final e in cat.entries)
          CategoryUsage(e.key, e.value.$1, e.value.$2),
      ]..sort((a, b) => b.bytes.compareTo(a.bytes)),
      byFolder: ([
        for (final e in fol.entries)
          FolderUsage(
            e.key,
            e.key == null ? rootName : (names[e.key] ?? '?'),
            e.value.$1,
            e.value.$2,
          ),
      ]..sort((a, b) => b.bytes.compareTo(a.bytes))).take(folderCount).toList(),
      largest: live.take(largestCount).toList(),
      trashedFiles: tFiles,
      trashedBytes: tBytes,
    );
  }
}
