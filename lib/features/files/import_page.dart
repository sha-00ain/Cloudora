import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../domain/index/import_sources.dart';
import '../../l10n/app_localizations.dart';
import 'files_controller.dart';

String importKindLabel(AppLocalizations l, ImportKind k) => switch (k) {
  ImportKind.channel => l.importKindChannel,
  ImportKind.group => l.importKindGroup,
  ImportKind.savedMessages => l.importKindSaved,
  ImportKind.person => l.importKindPerson,
};

IconData importKindIcon(ImportKind k) => switch (k) {
  ImportKind.channel => Icons.campaign_outlined,
  ImportKind.group => Icons.groups_outlined,
  ImportKind.savedMessages => Icons.bookmark_outline,
  ImportKind.person => Icons.person_outline,
};

/// Chats whose documents are shown in the Drive (read-only).
class ImportPage extends StatefulWidget {
  const ImportPage({required this.controller, super.key});
  final FilesController controller;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  ImportService get _service => widget.controller.services.imports!;
  List<ImportSource>? _sources;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await _service.sources();
    if (mounted) setState(() => _sources = list);
  }

  void _say(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(Future<List<ImportReport>> Function() job) async {
    final l = AppLocalizations.of(context);
    setState(() => _busy = true);
    final reports = await job();
    await widget.controller.reloadFolder();
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    final added = reports.fold<int>(0, (a, r) => a + r.added);
    final failed = [
      for (final r in reports)
        if (r.failed) r.source.title,
    ];
    _say(
      failed.isEmpty
          ? l.importResult(added)
          : l.importFailed(failed.join(', ')),
    );
  }

  Future<void> _add() async {
    final picked = await showModalBottomSheet<ImportSource>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PickSheet(service: _service),
    );
    if (picked == null || !mounted) return;
    await _run(() async => [await _service.add(picked)]);
  }

  Future<void> _remove(ImportSource s) async {
    final l = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.importRemoveTitle(s.title)),
        content: Text(l.importRemoveBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            key: const Key('import-remove-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.importRemove),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _service.remove(s.chatId);
    await widget.controller.reloadFolder();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final sources = _sources;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.importTitle),
        actions: [
          if (sources != null && sources.isNotEmpty)
            TextButton(
              key: const Key('import-scan'),
              onPressed: _busy ? null : () => _run(_service.scanAll),
              child: Text(l.importScan),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('import-add'),
        onPressed: _busy ? null : _add,
        icon: const Icon(Icons.add),
        label: Text(l.importAdd),
      ),
      body: sources == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.md, Gaps.md, 96),
              children: [
                Text(
                  l.importNote,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (_busy) ...[
                  const SizedBox(height: Gaps.sm),
                  const LinearProgressIndicator(),
                  Text(l.importBusy),
                ],
                const SizedBox(height: Gaps.md),
                if (sources.isEmpty)
                  Center(
                    child: Text(l.importEmpty, key: const Key('import-empty')),
                  ),
                for (final s in sources)
                  ListTile(
                    key: Key('import-source-${s.chatId}'),
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(importKindIcon(s.kind)),
                    title: Text(
                      s.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(importKindLabel(l, s.kind)),
                    trailing: IconButton(
                      key: Key('import-remove-${s.chatId}'),
                      tooltip: l.importRemove,
                      icon: const Icon(Icons.link_off),
                      onPressed: _busy ? null : () => _remove(s),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _PickSheet extends StatefulWidget {
  const _PickSheet({required this.service});
  final ImportService service;

  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  List<ImportSource>? _all;
  var _failed = false;
  var _query = '';

  @override
  void initState() {
    super.initState();
    widget.service.candidates().then(
      (list) {
        if (mounted) setState(() => _all = list);
      },
      onError: (Object _) {
        if (mounted) setState(() => _failed = true);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final all = _all;
    final shown = [
      for (final c in all ?? const <ImportSource>[])
        if (c.title.toLowerCase().contains(_query.toLowerCase())) c,
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(Gaps.md),
                child: TextField(
                  key: const Key('import-search'),
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: l.importSearch,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              Expanded(
                child: _failed
                    ? Center(child: Text(l.chatLoadFailed))
                    : all == null
                    ? const Center(child: CircularProgressIndicator())
                    : shown.isEmpty
                    ? Center(child: Text(l.importNoChats))
                    : ListView(
                        children: [
                          for (final c in shown)
                            ListTile(
                              key: Key('import-pick-${c.chatId}'),
                              leading: Icon(importKindIcon(c.kind)),
                              title: Text(
                                c.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(importKindLabel(l, c.kind)),
                              onTap: () => Navigator.pop(context, c),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
