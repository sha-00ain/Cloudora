import 'dart:convert';

import 'file_categories.dart';
import 'index_models.dart';
import 'index_repositories.dart';

/// What a rule looks at.
enum RuleKind { extension, category, nameContains }

/// "Files like this go to that folder."
final class FolderRule {
  const FolderRule({
    required this.kind,
    required this.value,
    required this.folderPath,
  });

  factory FolderRule.fromJson(Map<String, dynamic> j) => FolderRule(
    kind: RuleKind.values.firstWhere((k) => k.name == j['kind']),
    value: j['value'] as String,
    folderPath: [for (final s in j['path'] as List<dynamic>) s as String],
  );

  final RuleKind kind;

  /// Extension without dot, a [FileCategory] name, or a piece of a name.
  final String value;

  /// Target folder as path segments from the top level.
  final List<String> folderPath;

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'value': value,
    'path': folderPath,
  };

  bool matches(FileRecord f) {
    final v = value.trim().toLowerCase();
    if (v.isEmpty) return false;
    return switch (kind) {
      RuleKind.extension => extensionOf(f.name) == v.replaceFirst('.', ''),
      RuleKind.category => categoryOf(f.name, f.mimeType).name == v,
      RuleKind.nameContains => f.name.toLowerCase().contains(v),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is FolderRule &&
      other.kind == kind &&
      other.value == value &&
      other.folderPath.join('/') == folderPath.join('/');

  @override
  int get hashCode => Object.hash(kind, value, folderPath.join('/'));
}

/// How many files a run moved.
final class RulesReport {
  const RulesReport({this.moved = 0, this.failed = 0});
  final int moved;
  final int failed;
}

/// Saved rules plus the code that applies them. Only files lying at the top
/// level are moved (never ones the user already filed), the first matching
/// rule wins, and only the local index changes: nothing is sent to Telegram.
class FolderRules {
  FolderRules({
    required IndexMetaStore meta,
    required FileRepository files,
    required FolderRepository folders,
  }) : _meta = meta,
       _files = files,
       _folders = folders;

  static const metaKey = 'folder_rules';
  static const maxRules = 50;

  final IndexMetaStore _meta;
  final FileRepository _files;
  final FolderRepository _folders;

  Future<List<FolderRule>> rules() async {
    try {
      final text = await _meta.read(metaKey);
      if (text == null) return const [];
      return [
        for (final j in jsonDecode(text) as List<dynamic>)
          FolderRule.fromJson(j as Map<String, dynamic>),
      ];
    } on Object {
      return const [];
    }
  }

  Future<void> _save(List<FolderRule> rules) =>
      _meta.write(metaKey, jsonEncode([for (final r in rules) r.toJson()]));

  /// Adds a rule at the end (lowest priority). Duplicates are ignored.
  Future<void> add(FolderRule rule) async {
    final folderPath = [
      for (final s in rule.folderPath)
        if (s.trim().isNotEmpty) s.trim(),
    ];
    if (folderPath.isEmpty || rule.value.trim().isEmpty) {
      throw ArgumentError('a rule needs a value and a folder');
    }
    if (rule.kind == RuleKind.category &&
        !FileCategory.values.any(
          (c) => c.name == rule.value.trim().toLowerCase(),
        )) {
      throw ArgumentError('unknown category');
    }
    final clean = FolderRule(
      kind: rule.kind,
      value: rule.value.trim().toLowerCase(),
      folderPath: folderPath,
    );
    final all = [...await rules()];
    if (all.contains(clean)) return;
    if (all.length >= maxRules) throw StateError('too many rules');
    await _save([...all, clean]);
  }

  Future<void> removeAt(int index) async {
    final all = [...await rules()];
    if (index < 0 || index >= all.length) return;
    all.removeAt(index);
    await _save(all);
  }

  /// Which rule (if any) decides for [f].
  static FolderRule? ruleFor(List<FolderRule> rules, FileRecord f) {
    for (final r in rules) {
      if (r.matches(f)) return r;
    }
    return null;
  }

  Future<RulesReport> apply() async {
    final all = await rules();
    if (all.isEmpty) return const RulesReport();
    var moved = 0;
    var failed = 0;
    for (final f in await _files.all()) {
      if (f.folderId != null || f.isTrashed || f.state != FileState.present) {
        continue;
      }
      final rule = ruleFor(all, f);
      if (rule == null) continue;
      try {
        final target = await _folders.ensurePath(rule.folderPath);
        if (target == null) continue;
        await _files.move(f.id, folderId: target);
        moved++;
      } on Object {
        failed++;
      }
    }
    return RulesReport(moved: moved, failed: failed);
  }
}
