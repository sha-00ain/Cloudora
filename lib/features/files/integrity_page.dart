import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../core/format_bytes.dart';
import '../../domain/index/index_models.dart';
import '../../domain/index/integrity.dart';
import '../../l10n/app_localizations.dart';
import 'files_controller.dart';

/// Compares the local index with Telegram and lists what looks wrong.
class IntegrityPage extends StatefulWidget {
  const IntegrityPage({required this.controller, super.key});
  final FilesController controller;

  @override
  State<IntegrityPage> createState() => _IntegrityPageState();
}

class _IntegrityPageState extends State<IntegrityPage> {
  IntegrityReport? _report;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _recompute();
  }

  Future<void> _recompute() async {
    final all = await widget.controller.allRecords();
    if (mounted) setState(() => _report = IntegrityReport.of(all));
  }

  Future<void> _check() async {
    setState(() => _busy = true);
    await widget.controller.refresh(quiet: true);
    await _recompute();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _forget(List<FileRecord> files) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await widget.controller.forgetMissingFiles([for (final f in files) f.id]);
    await _recompute();
    messenger.showSnackBar(SnackBar(content: Text(l.integrityForgotten)));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final r = _report;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.integrityTitle),
        actions: [
          TextButton(
            key: const Key('integrity-check'),
            onPressed: _busy ? null : _check,
            child: Text(l.integrityCheck),
          ),
        ],
      ),
      body: r == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(Gaps.md),
              children: [
                if (_busy) ...[
                  const LinearProgressIndicator(),
                  Text(l.integrityChecking),
                  const SizedBox(height: Gaps.sm),
                ],
                Text(
                  r.healthy
                      ? l.integrityHealthy(r.checked)
                      : l.integrityProblems(r.problems, r.checked),
                  key: const Key('integrity-summary'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (r.missing.isNotEmpty) ...[
                  const SizedBox(height: Gaps.md),
                  Text(
                    l.integrityMissing(r.missing.length),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(
                    l.integrityMissingNote,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  for (final f in r.missing) _tile(f),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      key: const Key('integrity-forget'),
                      onPressed: () => _forget(r.missing),
                      child: Text(l.integrityForget),
                    ),
                  ),
                ],
                if (r.zeroSize.isNotEmpty) ...[
                  const SizedBox(height: Gaps.md),
                  Text(
                    l.integrityZero(r.zeroSize.length),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(
                    l.integrityZeroNote,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  for (final f in r.zeroSize) _tile(f),
                ],
              ],
            ),
    );
  }

  Widget _tile(FileRecord f) => ListTile(
    key: Key('integrity-file-${f.id}'),
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: Text(formatBytes(f.size)),
  );
}
