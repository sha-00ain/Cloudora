import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/auth/auth_state.dart';
import '../../l10n/app_localizations.dart';
import '../backup/backup_page.dart';
import 'gallery_host.dart';
import 'media_thumbnail.dart';

/// Opened from "Backup is on/off" at the top: the switch, what is not backed
/// up yet and a shortcut to the detailed backup settings (gear icon).
class BackupStatusPage extends StatelessWidget {
  const BackupStatusPage({required this.bundle, super.key});

  final GalleryBundle bundle;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final auth = AppScope.of(context).auth;
    final state = auth.state;
    final account = state is AuthAuthorized ? state.account : null;
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            key: const Key('backup-status-settings'),
            tooltip: l.photosBackupSettings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BackupPage(runner: bundle.runner),
              ),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([bundle.controller, bundle.runner]),
        builder: (context, _) {
          final on = bundle.runner.config.enabled;
          final c = bundle.controller;
          final pending = [
            for (final m in c.items)
              if (!c.isBackedUp(m)) m,
          ];
          return ListView(
            padding: const EdgeInsets.all(Gaps.md),
            children: [
              Text(
                on ? l.photosBackupOn : l.photosBackupOff,
                key: const Key('backup-status-title'),
                style: theme.textTheme.headlineMedium,
              ),
              const SizedBox(height: Gaps.md),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(Gaps.sm),
                  child: Column(
                    children: [
                      SwitchListTile(
                        key: const Key('backup-status-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(l.photosBackupLead),
                        value: on,
                        onChanged: (v) => bundle.setAutoBackup(context, on: v),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l.photosBackupAccount),
                        trailing: Text(account?.displayName ?? '—'),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l.photosBackupQuality),
                        trailing: Text(l.photosQualityOriginal),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Gaps.md),
              if (pending.isNotEmpty)
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(Gaps.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.error, color: theme.colorScheme.error),
                            const SizedBox(width: Gaps.sm),
                            Expanded(
                              child: Text(
                                l.photosNotBackedUp(pending.length),
                                key: const Key('backup-status-pending'),
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Gaps.sm),
                        SizedBox(
                          height: 72,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              for (final m in pending.take(6))
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: SizedBox(
                                      width: 72,
                                      child: MediaThumbnail(
                                        media: m,
                                        size: 144,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: Gaps.sm),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton(
                            key: const Key('backup-status-now'),
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              final n = await c.backUpAllNew();
                              messenger.showSnackBar(
                                SnackBar(content: Text(l.galleryQueued(n))),
                              );
                            },
                            child: Text(l.galleryBackUpNow),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: Gaps.md),
              Row(
                children: [
                  Icon(Icons.shield_outlined, color: theme.colorScheme.primary),
                  const SizedBox(width: Gaps.sm),
                  Expanded(
                    child: Text(
                      l.photosBackupInfo,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
