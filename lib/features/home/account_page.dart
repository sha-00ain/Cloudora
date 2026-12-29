import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/auth/auth_state.dart';
import '../../l10n/app_localizations.dart';
import '../branding/branding.dart';
import '../files/link_share_dialog.dart';
import '../privacy/vault_page.dart';
import '../profile/edit_profile_page.dart';
import '../profile/profile_avatar.dart';
import '../profile/profile_controller.dart';
import '../profile/sign_out.dart';
import '../settings/settings_page.dart';

/// Profile, laid out like Telegram's: big photo, name and status, the
/// Set Photo / Edit Info / Settings buttons, and a card with number, bio and
/// username.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  ProfileController? _profile;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_profile != null) return;
    final scope = AppScope.of(context);
    final factory = scope.profileFactory;
    if (factory == null) return;
    _profile = ProfileController(
      factory(),
      onChanged: scope.auth.refreshAccount,
    )..load();
  }

  @override
  void dispose() {
    _profile?.dispose();
    super.dispose();
  }

  Future<void> _setPhoto() async {
    final l = AppLocalizations.of(context);
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final path = await scope.filePicker.pickImage();
    if (path == null || _profile == null) return;
    final problem = await _profile!.changePhoto(path);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          problem == null ? l.profileSaved : profileErrorText(l, problem),
        ),
      ),
    );
  }

  void _edit() {
    final c = _profile;
    if (c == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => EditProfilePage(controller: c)),
    );
  }

  void _openSettings() {
    final l = AppLocalizations.of(context);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(l.profileSettings)),
          body: const SafeArea(child: SettingsPage()),
        ),
      ),
    );
  }

  Future<void> _copy(String text) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(
      SnackBar(
        content: Text(l.profileCopied),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final auth = AppScope.of(context).auth;

    return ListenableBuilder(
      listenable: Listenable.merge([auth, ?_profile]),
      builder: (context, _) {
        final state = auth.state;
        final account = state is AuthAuthorized ? state.account : null;
        final d = _profile?.details;
        final name = (d != null && d.displayName.isNotEmpty)
            ? d.displayName
            : (account?.displayName ?? l.accountUnknown);
        final phone = (d?.phone.isNotEmpty ?? false)
            ? d!.phone
            : account?.phoneNumber;
        final username = (d?.username.isNotEmpty ?? false)
            ? d!.username
            : account?.username;
        final bio = d?.bio ?? '';
        final initial = name.trim().isEmpty
            ? '?'
            : String.fromCharCode(name.trim().runes.first).toUpperCase();
        final status = switch (auth.connection) {
          ConnectionStatus.ready => l.profileOnline,
          ConnectionStatus.updating => l.statusUpdating,
          ConnectionStatus.connecting => l.statusConnecting,
          ConnectionStatus.waitingForNetwork => l.statusWaitingNetwork,
        };
        final editable = _profile != null;

        return ListView(
          padding: const EdgeInsets.fromLTRB(
            Gaps.md,
            Gaps.sm,
            Gaps.md,
            Gaps.xl,
          ),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                const SupportButton(),
                PopupMenuButton<String>(
                  key: const Key('profile-menu'),
                  tooltip: l.profileMenu,
                  onSelected: (_) => confirmSignOut(context),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      key: const Key('profile-menu-signout'),
                      value: 'out',
                      child: Text(l.signOut),
                    ),
                  ],
                ),
              ],
            ),
            Center(
              child: ProfileAvatar(
                key: ValueKey(account?.photoFileId),
                initial: initial,
                hasPhoto: account?.photoFileId != null,
                radius: 56,
              ),
            ),
            const SizedBox(height: Gaps.md),
            Text(
              name,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            Text(
              status,
              key: const Key('profile-status'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: Gaps.lg),
            Row(
              children: [
                _ActionTile(
                  key: const Key('profile-set-photo'),
                  icon: Icons.add_a_photo_outlined,
                  label: l.profileSetPhoto,
                  onTap: editable ? _setPhoto : null,
                ),
                const SizedBox(width: Gaps.sm),
                _ActionTile(
                  key: const Key('profile-edit'),
                  icon: Icons.edit_outlined,
                  label: l.profileEditInfo,
                  onTap: editable && !(_profile?.loading ?? true)
                      ? _edit
                      : null,
                ),
                const SizedBox(width: Gaps.sm),
                _ActionTile(
                  key: const Key('profile-settings'),
                  icon: Icons.settings_outlined,
                  label: l.profileSettings,
                  onTap: _openSettings,
                ),
              ],
            ),
            const SizedBox(height: Gaps.md),
            Card(
              child: Column(
                children: [
                  _InfoRow(
                    key: const Key('profile-phone'),
                    value: phone ?? '—',
                    label: l.profilePhone,
                    onTap: phone == null ? null : () => _copy(phone),
                  ),
                  if (editable)
                    _InfoRow(
                      key: const Key('profile-bio-row'),
                      value: bio.isEmpty ? l.profileNoBio : bio,
                      label: l.profileBio,
                      muted: bio.isEmpty,
                      onTap: bio.isEmpty ? _edit : () => _copy(bio),
                    ),
                  _InfoRow(
                    key: const Key('profile-username-row'),
                    value: (username == null || username.isEmpty)
                        ? l.profileNoUsername
                        : '@$username',
                    label: l.profileUsername,
                    muted: username == null || username.isEmpty,
                    onTap: (username == null || username.isEmpty)
                        ? (editable ? _edit : null)
                        : () => _copy('@$username'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Gaps.md),
            Card(
              child: ListTile(
                key: const Key('profile-vault'),
                leading: const Icon(Icons.lock_outline),
                title: Text(l.vaultTitle),
                subtitle: Text(l.vaultProfileHint),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openVault(context),
              ),
            ),
            Card(
              child: ListTile(
                key: const Key('profile-links'),
                leading: const Icon(Icons.link),
                title: Text(l.linksTitle),
                subtitle: Text(l.linksProfileHint),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SharedLinksPage(),
                  ),
                ),
              ),
            ),
            if (_profile?.loadFailed ?? false)
              Padding(
                padding: const EdgeInsets.only(top: Gaps.sm),
                child: Text(
                  l.profileLoadFailed,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(Radii.card),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.card),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Gaps.md),
            child: Opacity(
              opacity: onTap == null ? 0.5 : 1,
              child: Column(
                children: [
                  Icon(icon),
                  const SizedBox(height: Gaps.xs),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.value,
    required this.label,
    required this.onTap,
    this.muted = false,
    super.key,
  });

  final String value;
  final String label;
  final bool muted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      onTap: onTap,
      title: Text(
        value,
        style: muted ? TextStyle(color: theme.colorScheme.outline) : null,
      ),
      subtitle: Text(label),
    );
  }
}
