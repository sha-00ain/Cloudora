import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/format_bytes.dart';
import '../../domain/cache/cache_manager.dart';
import '../../l10n/app_localizations.dart';
import 'settings_widgets.dart';

/// Size of Telegram's cache and a button to clear it.
class DataStoragePage extends StatefulWidget {
  const DataStoragePage({super.key});

  @override
  State<DataStoragePage> createState() => _DataStoragePageState();
}

class _DataStoragePageState extends State<DataStoragePage> {
  CacheStats? _stats;
  bool _busy = false;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final drive = AppScope.of(context).backupHub?.drive.value;
    final s = await drive?.cacheStats();
    if (mounted) setState(() => _stats = s);
  }

  Future<void> _clear() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final drive = AppScope.of(context).backupHub?.drive.value;
    if (drive == null) {
      messenger.showSnackBar(SnackBar(content: Text(l.dataNotReady)));
      return;
    }
    setState(() => _busy = true);
    final freed = await drive.clearCache();
    if (!mounted) return;
    setState(() => _busy = false);
    messenger.showSnackBar(
      SnackBar(content: Text(freed == null ? l.dataBusy : l.dataCleared)),
    );
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final s = _stats;
    return SettingsSubPage(
      title: l.dataTitle,
      children: [
        SettingsGroup(
          title: l.dataCacheTitle,
          children: [
            ListTile(
              title: Text(
                s == null
                    ? '…'
                    : l.dataCacheSize(formatBytes(s.bytes), s.fileCount),
              ),
              subtitle: Text(l.dataCacheHint),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  key: const Key('data-clear-cache'),
                  onPressed: _busy ? null : _clear,
                  child: Text(l.dataClear),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
