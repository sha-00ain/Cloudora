import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../domain/index/file_categories.dart';
import '../../domain/index/folder_rules.dart';
import '../../l10n/app_localizations.dart';
import 'files_controller.dart';

/// Rules like "PDF files go to Documents/PDF", applied on request.
class FolderRulesPage extends StatefulWidget {
  const FolderRulesPage({required this.controller, super.key});

  final FilesController controller;

  @override
  State<FolderRulesPage> createState() => _FolderRulesPageState();
}

class _FolderRulesPageState extends State<FolderRulesPage> {
  List<FolderRule> _rules = const [];
  var _loaded = false;
  var _busy = false;

  FolderRules? get _store => widget.controller.services.rules;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final r = await _store?.rules() ?? const <FolderRule>[];
    if (!mounted) return;
    setState(() {
      _rules = r;
      _loaded = true;
    });
  }

  String _kindLabel(AppLocalizations l, RuleKind k) => switch (k) {
    RuleKind.extension => l.rulesKindExtension,
    RuleKind.category => l.rulesKindCategory,
    RuleKind.nameContains => l.rulesKindName,
  };

  Future<void> _add() async {
    final l = AppLocalizations.of(context);
    final store = _store;
    if (store == null) return;
    var kind = RuleKind.extension;
    final value = TextEditingController();
    final folder = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(l.rulesAdd),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButton<RuleKind>(
                  key: const Key('rule-kind'),
                  value: kind,
                  isExpanded: true,
                  items: [
                    for (final k in RuleKind.values)
                      DropdownMenuItem(value: k, child: Text(_kindLabel(l, k))),
                  ],
                  onChanged: (k) => setState(() => kind = k ?? kind),
                ),
                TextField(
                  key: const Key('rule-value'),
                  controller: value,
                  decoration: InputDecoration(
                    labelText: l.rulesValue,
                    helperText: kind == RuleKind.category
                        ? FileCategory.values.map((c) => c.name).join(', ')
                        : null,
                  ),
                ),
                TextField(
                  key: const Key('rule-folder'),
                  controller: folder,
                  decoration: InputDecoration(
                    labelText: l.rulesFolder,
                    hintText: 'Documents/PDF',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l.cancel),
            ),
            FilledButton(
              key: const Key('rule-save'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l.noteSave),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await store.add(
        FolderRule(
          kind: kind,
          value: value.text,
          folderPath: folder.text.split('/'),
        ),
      );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l.rulesInvalid)));
      }
    }
    await _reload();
  }

  Future<void> _apply() async {
    final store = _store;
    if (store == null || _busy) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final r = await store.apply();
    await widget.controller.reloadFolder();
    if (!mounted) return;
    setState(() => _busy = false);
    messenger.showSnackBar(
      SnackBar(content: Text(l.rulesResult(r.moved, r.failed))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.rulesTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('rules-add'),
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: Text(l.rulesAdd),
      ),
      body: ListView(
        padding: const EdgeInsets.all(Gaps.md),
        children: [
          Text(l.rulesNote),
          const SizedBox(height: Gaps.sm),
          FilledButton.tonalIcon(
            key: const Key('rules-apply'),
            onPressed: _rules.isEmpty || _busy ? null : _apply,
            icon: const Icon(Icons.auto_fix_high),
            label: Text(l.rulesApply),
          ),
          const SizedBox(height: Gaps.sm),
          if (_loaded && _rules.isEmpty)
            Padding(
              padding: const EdgeInsets.all(Gaps.lg),
              child: Text(
                l.rulesEmpty,
                key: const Key('rules-empty'),
                textAlign: TextAlign.center,
              ),
            ),
          for (var i = 0; i < _rules.length; i++)
            ListTile(
              key: Key('rule-$i'),
              leading: const Icon(Icons.rule_folder_outlined),
              title: Text(
                '${_kindLabel(l, _rules[i].kind)}: ${_rules[i].value}',
              ),
              subtitle: Text(_rules[i].folderPath.join(' / ')),
              trailing: IconButton(
                key: Key('rule-remove-$i'),
                tooltip: l.removeLabel,
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  await _store?.removeAt(i);
                  await _reload();
                },
              ),
            ),
        ],
      ),
    );
  }
}
