import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/auth/auth_state.dart';
import '../../l10n/app_localizations.dart';
import '../gallery/backup_status_page.dart';
import '../gallery/gallery_host.dart';
import '../profile/profile_avatar.dart';
import 'account_sheet.dart';
import 'create_sheet.dart';

/// The bar at the top of Photos and Collections: logo and "Backup is on/off"
/// (opens the backup page), "+" (create new) and the profile picture with the
/// account switcher.
class PhotosTopBar extends StatelessWidget {
  const PhotosTopBar({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final bundle = GalleryHost.maybeOf(context);
    final auth = AppScope.of(context).auth;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
      child: Row(
        children: [
          Icon(Icons.cloud_circle, size: 36, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              key: const Key('top-backup-status'),
              borderRadius: BorderRadius.circular(20),
              onTap: bundle == null
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => BackupStatusPage(bundle: bundle),
                      ),
                    ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: bundle == null
                    ? Text('Cloudora', style: theme.textTheme.titleMedium)
                    : ListenableBuilder(
                        listenable: bundle.runner,
                        builder: (_, _) => Text(
                          bundle.runner.config.enabled
                              ? l.photosBackupOn
                              : l.photosBackupOff,
                          key: const Key('top-backup-text'),
                          style: theme.textTheme.titleMedium,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
              ),
            ),
          ),
          IconButton(
            key: const Key('top-create'),
            tooltip: l.createNew,
            icon: const Icon(Icons.add),
            onPressed: () => showCreateSheet(context),
          ),
          ListenableBuilder(
            listenable: auth,
            builder: (context, _) {
              final state = auth.state;
              final account = state is AuthAuthorized ? state.account : null;
              final name = account?.displayName ?? '';
              final initial = name.trim().isEmpty
                  ? '?'
                  : String.fromCharCode(name.trim().runes.first).toUpperCase();
              return InkWell(
                key: const Key('top-avatar'),
                borderRadius: BorderRadius.circular(24),
                onTap: () => showAccountSheet(context),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: ProfileAvatar(
                    key: ValueKey(account?.photoFileId),
                    initial: initial,
                    hasPhoto: account?.photoFileId != null,
                    radius: 17,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
