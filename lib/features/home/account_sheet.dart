import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/accounts/accounts_controller.dart';
import '../../domain/auth/auth_state.dart';
import '../../l10n/app_localizations.dart';
import '../gallery/backup_status_page.dart';
import '../gallery/gallery_host.dart';
import '../gallery/photos_view_page.dart';
import '../profile/profile_avatar.dart';
import '../settings/settings_page.dart';
import 'account_page.dart';

/// The profile-picture popup: who you are, the account list (tap the arrow)
/// with "Add account", a backup card and the main pages.
Future<void> showAccountSheet(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => _AccountDialog(host: context),
);

class _AccountDialog extends StatefulWidget {
  const _AccountDialog({required this.host});

  /// Context under the shell (the dialog's own context has no gallery host).
  final BuildContext host;

  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  var _expanded = false;

  void _push(Widget page) {
    final nav = Navigator.of(widget.host);
    Navigator.of(context).pop();
    nav.push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scope = AppScope.of(context);
    final bundle = GalleryHost.maybeOf(widget.host);
    final accounts = scope.accounts;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: ListenableBuilder(
          listenable: Listenable.merge([scope.auth, ?accounts]),
          builder: (context, _) {
            final state = scope.auth.state;
            final account = state is AuthAuthorized ? state.account : null;
            final name = account?.displayName ?? l.accountUnknown;
            final initial = name.trim().isEmpty
                ? '?'
                : String.fromCharCode(name.trim().runes.first).toUpperCase();
            return SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      key: const Key('sheet-close'),
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  Material(
                    color: theme.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(24),
                    child: Column(
                      children: [
                        ListTile(
                          key: const Key('sheet-account'),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                          leading: ProfileAvatar(
                            key: ValueKey(account?.photoFileId),
                            initial: initial,
                            hasPhoto: account?.photoFileId != null,
                            radius: 22,
                          ),
                          title: Text(name, style: theme.textTheme.titleMedium),
                          subtitle: Text(
                            account?.phoneNumber ?? account?.username ?? '',
                          ),
                          trailing: accounts == null
                              ? null
                              : Icon(
                                  _expanded
                                      ? Icons.expand_less
                                      : Icons.expand_more,
                                ),
                          onTap: accounts == null
                              ? null
                              : () => setState(() => _expanded = !_expanded),
                        ),
                        if (_expanded && accounts != null)
                          ..._accountRows(context, accounts, l),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (bundle != null) _backupCard(context, bundle, l),
                  const SizedBox(height: 8),
                  Material(
                    color: theme.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(24),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        ListTile(
                          key: const Key('sheet-profile'),
                          leading: const Icon(Icons.account_circle_outlined),
                          title: Text(l.navAccount),
                          onTap: () => _push(
                            Scaffold(
                              appBar: AppBar(),
                              body: const SafeArea(child: AccountPage()),
                            ),
                          ),
                        ),
                        ListTile(
                          key: const Key('sheet-photos-settings'),
                          leading: const Icon(
                            Icons.photo_size_select_large_outlined,
                          ),
                          title: Text(l.photosViewTitle),
                          onTap: () => _push(const PhotosViewPage()),
                        ),
                        if (bundle != null)
                          ListTile(
                            key: const Key('sheet-backup-settings'),
                            leading: const Icon(Icons.backup_outlined),
                            title: Text(l.photosBackupSettings),
                            onTap: () =>
                                _push(BackupStatusPage(bundle: bundle)),
                          ),
                        ListTile(
                          key: const Key('sheet-settings'),
                          leading: const Icon(Icons.settings_outlined),
                          title: Text(l.navSettings),
                          onTap: () => _push(
                            Scaffold(
                              appBar: AppBar(title: Text(l.navSettings)),
                              body: const SafeArea(child: SettingsPage()),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _accountRows(
    BuildContext context,
    AccountsController c,
    AppLocalizations l,
  ) {
    final theme = Theme.of(context);
    return [
      const Divider(height: 1),
      for (final a in c.accounts)
        ListTile(
          key: Key('sheet-account-${a.id}'),
          leading: CircleAvatar(
            child: Text(
              a.label.trim().isEmpty
                  ? '?'
                  : a.label.trim().characters.first.toUpperCase(),
            ),
          ),
          title: Text(a.label.isEmpty ? l.accountNew : a.label),
          subtitle: a.phone == null ? null : Text(a.phone!),
          trailing: a.id == c.activeId
              ? Icon(Icons.check_circle, color: theme.colorScheme.primary)
              : (a.unread > 0 ? Badge(label: Text('${a.unread}')) : null),
          onTap: a.id == c.activeId
              ? null
              : () async {
                  Navigator.of(context).pop();
                  await c.switchTo(a.id);
                },
        ),
      if (c.canAdd)
        ListTile(
          key: const Key('sheet-add-account'),
          leading: const CircleAvatar(child: Icon(Icons.add)),
          title: Text(l.accountAdd),
          onTap: () async {
            Navigator.of(context).pop();
            await c.addAccount();
          },
        ),
    ];
  }

  Widget _backupCard(
    BuildContext context,
    GalleryBundle bundle,
    AppLocalizations l,
  ) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: bundle.runner,
      builder: (context, _) {
        final on = bundle.runner.config.enabled;
        return Material(
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      on ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      on ? l.photosBackupOn : l.photosBackupOff,
                      style: theme.textTheme.titleMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(l.photosBackupCardHint, style: theme.textTheme.bodySmall),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const Key('sheet-backup-toggle'),
                    onPressed: () => bundle.setAutoBackup(context, on: !on),
                    child: Text(
                      on ? l.photosTurnOffBackup : l.photosTurnOnBackup,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
