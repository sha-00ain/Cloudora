import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../data/io/background_keeper.dart';
import '../../data/io/desktop_background.dart';
import '../../l10n/app_localizations.dart';
import 'backup_runner.dart';

/// Auto-backup settings: switch, folders, "back up now".
class BackupPage extends StatelessWidget {
  const BackupPage({required this.runner, super.key});

  final BackupRunner runner;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.backupTitle)),
      body: ListenableBuilder(
        listenable: runner,
        builder: (context, _) {
          final r = runner;
          final theme = Theme.of(context);
          return ListView(
            padding: const EdgeInsets.all(Gaps.md),
            children: [
              if (Platform.isAndroid)
                Builder(
                  builder: (context) {
                    final settings = AppScope.of(context).settings;
                    return SwitchListTile(
                      key: const Key('backup-background'),
                      title: Text(l.backupBackground),
                      subtitle: Text(l.backupBackgroundNote),
                      value: settings.flag('backup.background', fallback: true),
                      onChanged: (v) {
                        settings.setPref('backup.background', v);
                        unawaited(
                          BackgroundKeeper.androidService(
                            v && r.config.enabled,
                            'Cloudora backup',
                          ),
                        );
                      },
                    );
                  },
                ),
              if (DesktopBackground.supported)
                ListenableBuilder(
                  listenable: DesktopBackground.instance,
                  builder: (context, _) => Column(
                    children: [
                      SwitchListTile(
                        key: const Key('backup-tray'),
                        title: Text(l.backupTray),
                        subtitle: Text(l.backupTrayNote),
                        value: DesktopBackground.instance.tray,
                        onChanged: (v) =>
                            unawaited(DesktopBackground.instance.setTray(v)),
                      ),
                      SwitchListTile(
                        key: const Key('backup-startup'),
                        title: Text(l.backupStartup),
                        subtitle: Text(l.backupStartupNote),
                        value: DesktopBackground.instance.startup,
                        onChanged: (v) =>
                            unawaited(DesktopBackground.instance.setStartup(v)),
                      ),
                    ],
                  ),
                ),
              SwitchListTile(
                key: const Key('backup-switch'),
                title: Text(l.backupEnable),
                subtitle: Text(l.backupExplain),
                value: r.config.enabled,
                onChanged: (v) => unawaited(r.setEnabled(v)),
              ),
              SwitchListTile(
                key: const Key('backup-wifi-only'),
                title: Text(l.wifiOnly),
                value: r.config.wifiOnly,
                onChanged: (v) => unawaited(r.setWifiOnly(v)),
              ),
              ListTile(
                key: const Key('backup-window'),
                title: Text(l.backupWindowTitle),
                subtitle: Text(
                  r.config.hasWindow
                      ? l.backupWindowValue(
                          r.config.windowStartHour!,
                          r.config.windowEndHour!,
                        )
                      : l.backupWindowAnytime,
                ),
                trailing: r.config.hasWindow
                    ? IconButton(
                        key: const Key('backup-window-clear'),
                        icon: const Icon(Icons.close),
                        onPressed: () => unawaited(r.setWindow(null, null)),
                      )
                    : null,
                onTap: () async {
                  final from = await showTimePicker(
                    context: context,
                    helpText: l.backupWindowFrom,
                    initialTime: TimeOfDay(
                      hour: r.config.windowStartHour ?? 1,
                      minute: 0,
                    ),
                  );
                  if (from == null || !context.mounted) return;
                  final to = await showTimePicker(
                    context: context,
                    helpText: l.backupWindowTo,
                    initialTime: TimeOfDay(
                      hour: r.config.windowEndHour ?? 6,
                      minute: 0,
                    ),
                  );
                  if (to == null) return;
                  await r.setWindow(from.hour, to.hour);
                },
              ),
              if (r.permissionDenied)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
                  child: Text(
                    l.backupPermissionDenied,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              const Divider(),
              Text(l.backupFolders, style: theme.textTheme.titleSmall),
              if (r.config.folders.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
                  child: Text(l.backupNoFolders),
                ),
              for (final f in r.config.folders)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(f, maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(
                    tooltip: l.backupRemoveFolder,
                    icon: const Icon(Icons.close),
                    onPressed: () => unawaited(r.removeFolder(f)),
                  ),
                ),
              const SizedBox(height: Gaps.sm),
              Wrap(
                spacing: Gaps.sm,
                runSpacing: Gaps.sm,
                children: [
                  for (final p in r.presets)
                    ActionChip(
                      avatar: const Icon(Icons.add, size: 18),
                      label: Text(
                        p.id == 'camera' ? l.backupCamera : l.backupPictures,
                      ),
                      onPressed: () => unawaited(r.addFolder(p.path)),
                    ),
                  ActionChip(
                    key: const Key('backup-add-folder'),
                    avatar: const Icon(Icons.create_new_folder_outlined),
                    label: Text(l.backupAddFolder),
                    onPressed: () async {
                      final path = await r.platform.pickFolder();
                      if (path != null) await r.addFolder(path);
                    },
                  ),
                ],
              ),
              const Divider(height: Gaps.xl),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: r.running
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.backup_outlined),
                title: Text(r.running ? l.backupRunning : l.backupStatus),
                subtitle: Text(
                  r.last.finishedAt == null
                      ? l.backupNeverRun
                      : l.backupLastResult(
                          r.last.queued,
                          r.last.alreadyDone,
                          r.last.failed,
                        ),
                ),
              ),
              if (r.last.missingFolders > 0)
                Text(
                  l.backupMissingFolders(r.last.missingFolders),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              const SizedBox(height: Gaps.sm),
              Row(
                children: [
                  FilledButton.icon(
                    key: const Key('backup-now'),
                    onPressed: r.running || !r.config.enabled
                        ? null
                        : () => unawaited(r.runNow(force: true)),
                    icon: const Icon(Icons.sync),
                    label: Text(l.backupNow),
                  ),
                  const SizedBox(width: Gaps.sm),
                  TextButton(
                    onPressed: () => unawaited(r.forgetHistory()),
                    child: Text(l.backupForget),
                  ),
                ],
              ),
              const SizedBox(height: Gaps.md),
              Text(l.backupLimits, style: theme.textTheme.bodySmall),
            ],
          );
        },
      ),
    );
  }
}
