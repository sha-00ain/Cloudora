import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../core/format_bytes.dart';
import '../../domain/index/drive_tools.dart';
import '../../domain/index/index_models.dart';
import '../../l10n/app_localizations.dart';
import 'collection_labels.dart';
import 'files_controller.dart';

// --------------------------------------------------------------- analytics

class StorageAnalyticsPage extends StatefulWidget {
  const StorageAnalyticsPage({required this.controller, super.key});
  final FilesController controller;

  @override
  State<StorageAnalyticsPage> createState() => _StorageAnalyticsPageState();
}

class _StorageAnalyticsPageState extends State<StorageAnalyticsPage> {
  DriveAnalytics? _data;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final files = await widget.controller.allRecords();
    final folders = await widget.controller.allFolders();
    if (!mounted) return;
    setState(() => _data = DriveAnalytics.compute(files, folders));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final d = _data;
    return Scaffold(
      appBar: AppBar(title: Text(l.toolsStorageTitle)),
      body: d == null
          ? const Center(child: CircularProgressIndicator())
          : d.totalFiles == 0 && d.trashedFiles == 0
          ? Center(child: Text(l.toolsStorageEmpty))
          : ListView(
              key: const Key('analytics-list'),
              padding: const EdgeInsets.all(Gaps.md),
              children: [
                Text(
                  l.homeStorageSummary(d.totalFiles, formatBytes(d.totalBytes)),
                  key: const Key('analytics-total'),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: Gaps.xs),
                Text(
                  l.toolsStorageNote,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: Gaps.md),
                _heading(context, l.toolsStorageByType),
                for (final c in d.byCategory)
                  _BarRow(
                    label: categoryLabel(l, c.category),
                    detail: l.homeStorageSummary(c.count, formatBytes(c.bytes)),
                    fraction: d.totalBytes == 0 ? 0 : c.bytes / d.totalBytes,
                  ),
                const SizedBox(height: Gaps.md),
                _heading(context, l.toolsStorageFolders),
                for (final f in d.byFolder)
                  _BarRow(
                    label: f.folderId == null ? l.toolsRoot : f.name,
                    detail: l.homeStorageSummary(f.count, formatBytes(f.bytes)),
                    fraction: d.totalBytes == 0 ? 0 : f.bytes / d.totalBytes,
                  ),
                const SizedBox(height: Gaps.md),
                _heading(context, l.toolsStorageLargest),
                for (final f in d.largest)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      f.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(formatBytes(f.size)),
                  ),
                if (d.trashedFiles > 0) ...[
                  const SizedBox(height: Gaps.md),
                  Text(
                    l.toolsStorageTrash(
                      d.trashedFiles,
                      formatBytes(d.trashedBytes),
                    ),
                    key: const Key('analytics-trash'),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: Gaps.sm),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _BarRow extends StatelessWidget {
  const _BarRow({
    required this.label,
    required this.detail,
    required this.fraction,
  });

  final String label;
  final String detail;
  final double fraction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Gaps.xs),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            Text(detail, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        const SizedBox(height: 2),
        LinearProgressIndicator(value: fraction.clamp(0.0, 1.0)),
      ],
    ),
  );
}

// -------------------------------------------------------------- duplicates

class DuplicatesPage extends StatefulWidget {
  const DuplicatesPage({required this.controller, super.key});
  final FilesController controller;

  @override
  State<DuplicatesPage> createState() => _DuplicatesPageState();
}

class _DuplicatesPageState extends State<DuplicatesPage> {
  List<DuplicateGroup>? _groups;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final files = await widget.controller.allRecords();
    if (!mounted) return;
    setState(() => _groups = DriveTools.findDuplicates(files));
  }

  Future<void> _trash(List<FileRecord> extras) async {
    final l = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(l.toolsDupConfirm(extras.length)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('dup-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.trashLabel),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await widget.controller.trashIds([for (final f in extras) f.id]);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final groups = _groups;
    final wasted = groups?.fold<int>(0, (a, g) => a + g.wastedBytes) ?? 0;
    return Scaffold(
      appBar: AppBar(title: Text(l.toolsDupTitle)),
      body: groups == null
          ? const Center(child: CircularProgressIndicator())
          : groups.isEmpty
          ? Center(child: Text(l.toolsDupNone, key: const Key('dup-none')))
          : ListView(
              padding: const EdgeInsets.all(Gaps.md),
              children: [
                Text(
                  l.toolsDupNote,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: Gaps.sm),
                Text(
                  l.toolsDupSummary(formatBytes(wasted), groups.length),
                  key: const Key('dup-summary'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: Gaps.sm),
                FilledButton.tonal(
                  key: const Key('dup-trash-all'),
                  onPressed: () =>
                      _trash([for (final g in groups) ...g.extras]),
                  child: Text(l.toolsDupTrashAll),
                ),
                const SizedBox(height: Gaps.md),
                for (final g in groups)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(Gaps.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            g.name,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            l.toolsDupGroup(
                              g.files.length,
                              formatBytes(g.size),
                            ),
                          ),
                          Text(
                            l.toolsDupKeep,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton(
                              key: Key('dup-trash-${g.keeper.id}'),
                              onPressed: () => _trash(g.extras),
                              child: Text(l.toolsDupTrashGroup),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

// ------------------------------------------------------------- bulk rename

enum _RenameMode { replace, affix, sequence }

class BulkRenamePage extends StatefulWidget {
  const BulkRenamePage({
    required this.controller,
    required this.files,
    super.key,
  });
  final FilesController controller;

  /// The files to rename, in the order they are shown.
  final List<FileRecord> files;

  @override
  State<BulkRenamePage> createState() => _BulkRenamePageState();
}

class _BulkRenamePageState extends State<BulkRenamePage> {
  var _mode = _RenameMode.replace;
  final _find = TextEditingController();
  final _with = TextEditingController();
  final _prefix = TextEditingController();
  final _suffix = TextEditingController();
  final _base = TextEditingController();
  final _start = TextEditingController(text: '1');
  List<FileRecord> _others = const [];
  var _busy = false;

  @override
  void initState() {
    super.initState();
    for (final t in [_find, _with, _prefix, _suffix, _base, _start]) {
      t.addListener(_refresh);
    }
    widget.controller.allRecords().then((all) {
      if (mounted) setState(() => _others = all);
    });
  }

  @override
  void dispose() {
    for (final t in [_find, _with, _prefix, _suffix, _base, _start]) {
      t.dispose();
    }
    super.dispose();
  }

  void _refresh() => setState(() {});

  RenameRule get _rule => switch (_mode) {
    _RenameMode.replace => ReplaceRule(_find.text, _with.text),
    _RenameMode.affix => AffixRule(prefix: _prefix.text, suffix: _suffix.text),
    _RenameMode.sequence => SequenceRule(
      _base.text,
      start: int.tryParse(_start.text.trim()) ?? 1,
    ),
  };

  List<RenamePreview> get _preview =>
      BulkRenamer.preview(widget.files, _rule, others: _others);

  Future<void> _apply(List<RenamePreview> p) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final r = await widget.controller.renameMany({
      for (final e in p)
        if (e.willRename) e.file.id: e.newName,
    });
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(l.toolsRenameResult(r.done.length, r.failed.length)),
      ),
    );
    Navigator.of(context).pop();
  }

  String _statusText(AppLocalizations l, RenameStatus s) => switch (s) {
    RenameStatus.ok => '',
    RenameStatus.unchanged => l.toolsRenameUnchanged,
    RenameStatus.invalid => l.toolsRenameInvalid,
    RenameStatus.conflict => l.toolsRenameConflict,
  };

  Widget _field(
    String key,
    TextEditingController c,
    String label, {
    TextInputType? type,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: Gaps.sm),
    child: TextField(
      key: Key(key),
      controller: c,
      keyboardType: type,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final preview = _preview;
    final count = preview.where((e) => e.willRename).length;
    final blocked = preview.any(
      (e) =>
          e.status == RenameStatus.conflict || e.status == RenameStatus.invalid,
    );
    return Scaffold(
      appBar: AppBar(title: Text(l.toolsRenameTitle)),
      body: ListView(
        padding: const EdgeInsets.all(Gaps.md),
        children: [
          SegmentedButton<_RenameMode>(
            key: const Key('rename-mode'),
            segments: [
              ButtonSegment(
                value: _RenameMode.replace,
                label: Text(l.toolsRenameReplace),
              ),
              ButtonSegment(
                value: _RenameMode.affix,
                label: Text(l.toolsRenameAffix),
              ),
              ButtonSegment(
                value: _RenameMode.sequence,
                label: Text(l.toolsRenameSeq),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: Gaps.md),
          if (_mode == _RenameMode.replace) ...[
            _field('rename-find', _find, l.toolsRenameFind),
            _field('rename-with', _with, l.toolsRenameWith),
          ] else if (_mode == _RenameMode.affix) ...[
            _field('rename-prefix', _prefix, l.toolsRenamePrefix),
            _field('rename-suffix', _suffix, l.toolsRenameSuffix),
          ] else ...[
            _field('rename-base', _base, l.toolsRenameBase),
            _field(
              'rename-start',
              _start,
              l.toolsRenameStart,
              type: TextInputType.number,
            ),
          ],
          const Divider(),
          for (final e in preview)
            ListTile(
              key: Key('preview-${e.file.id}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                e.file.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                e.status == RenameStatus.invalid ? '—' : '→ ${e.newName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: e.status == RenameStatus.ok
                  ? const Icon(Icons.check, size: 18)
                  : Text(
                      _statusText(l, e.status),
                      style: TextStyle(
                        color: e.status == RenameStatus.unchanged
                            ? null
                            : Theme.of(context).colorScheme.error,
                      ),
                    ),
            ),
          const SizedBox(height: Gaps.md),
          FilledButton(
            key: const Key('rename-apply'),
            onPressed: (count == 0 || blocked || _busy)
                ? null
                : () => _apply(preview),
            child: Text(l.toolsRenameApply(count)),
          ),
        ],
      ),
    );
  }
}
