import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../domain/auth/auth_state.dart';
import '../../l10n/app_localizations.dart';
import '../backup/backup_page.dart';
import '../home/accounts_section.dart';
import '../profile/profile_avatar.dart';
import '../security/devices_page.dart';
import '../security/privacy_security_page.dart';
import '../branding/branding.dart';
import '../feedback/feedback_page.dart';
import 'about_page.dart';
import 'account_settings_page.dart';
import 'appearance_page.dart';
import 'data_storage_page.dart';
import 'language_page.dart';
import 'settings_controller.dart';
import 'settings_widgets.dart';

/// Settings, laid out like Telegram's: your photo, name and number on top,
/// the accounts, then one coloured row per area.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scope = AppScope.of(context);
    final auth = scope.auth;

    return ListenableBuilder(
      listenable: Listenable.merge([scope.settings, auth]),
      builder: (context, _) {
        final state = auth.state;
        final account = state is AuthAuthorized ? state.account : null;
        final name = account?.displayName ?? l.accountUnknown;
        final initial = name.trim().isEmpty
            ? '?'
            : String.fromCharCode(name.trim().runes.first).toUpperCase();
        return ListView(
          padding: const EdgeInsets.fromLTRB(
            Gaps.md,
            Gaps.md,
            Gaps.md,
            Gaps.xl,
          ),
          children: [
            Stack(
              children: [
                const Align(
                  alignment: AlignmentDirectional.topEnd,
                  child: SupportButton(),
                ),
                Center(
                  child: Column(
                    children: [
                      ProfileAvatar(
                        key: ValueKey(
                          'settings-avatar-${account?.photoFileId}',
                        ),
                        initial: initial,
                        hasPhoto: account?.photoFileId != null,
                        radius: 40,
                      ),
                      const SizedBox(height: Gaps.sm),
                      Text(
                        name,
                        key: const Key('settings-name'),
                        style: theme.textTheme.titleLarge,
                      ),
                      if (account?.phoneNumber != null)
                        Text(
                          AppScope.of(context).settings.streamerMode
                              ? maskPhone(account!.phoneNumber!)
                              : account!.phoneNumber!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gaps.lg),
            if (scope.accounts != null)
              AccountsSection(accounts: scope.accounts!),
            SettingsGroup(
              children: [
                SettingsRow(
                  key: const Key('settings-account'),
                  icon: Icons.person,
                  color: SettingsColors.blue,
                  title: l.settingsMenuAccount,
                  subtitle: l.settingsMenuAccountHint,
                  onTap: () => _push(context, const AccountSettingsPage()),
                ),
                SettingsRow(
                  key: const Key('settings-appearance'),
                  icon: Icons.palette,
                  color: SettingsColors.orange,
                  title: l.settingsMenuAppearance,
                  subtitle: l.settingsMenuAppearanceHint,
                  onTap: () => _push(context, const AppearancePage()),
                ),
                SettingsRow(
                  key: const Key('settings-privacy'),
                  icon: Icons.vpn_key,
                  color: SettingsColors.green,
                  title: l.settingsMenuPrivacy,
                  subtitle: l.settingsMenuPrivacyHint,
                  onTap: () => _push(context, const PrivacySecurityPage()),
                ),
                if (scope.securityFactory != null)
                  SettingsRow(
                    key: const Key('settings-devices'),
                    icon: Icons.laptop,
                    color: SettingsColors.teal,
                    title: l.settingsMenuDevices,
                    subtitle: l.settingsMenuDevicesHint,
                    onTap: () => _push(
                      context,
                      DevicesPage(gateway: scope.securityFactory!()),
                    ),
                  ),
                SettingsRow(
                  key: const Key('settings-data'),
                  icon: Icons.donut_large,
                  color: SettingsColors.indigo,
                  title: l.settingsMenuData,
                  subtitle: l.settingsMenuDataHint,
                  onTap: () => _push(context, const DataStoragePage()),
                ),
                if (scope.backupHub != null)
                  ValueListenableBuilder(
                    valueListenable: scope.backupHub!,
                    builder: (context, runner, _) => SettingsRow(
                      key: const Key('settings-backup'),
                      icon: Icons.cloud_upload,
                      color: SettingsColors.teal,
                      title: l.settingsMenuBackup,
                      subtitle: runner == null
                          ? l.settingsBackupWait
                          : l.settingsMenuBackupHint,
                      onTap: runner == null
                          ? null
                          : () => _push(context, BackupPage(runner: runner)),
                    ),
                  ),
                SettingsRow(
                  key: const Key('settings-language'),
                  icon: Icons.language,
                  color: SettingsColors.purple,
                  title: l.settingsMenuLanguage,
                  subtitle: languageName(
                    l,
                    scope.settings.locale?.languageCode,
                  ),
                  onTap: () => _push(context, const LanguagePage()),
                ),
                if (scope.feedback != null)
                  SettingsRow(
                    key: const Key('settings-feedback'),
                    icon: Icons.feedback,
                    color: SettingsColors.orange,
                    title: l.settingsMenuFeedback,
                    subtitle: l.settingsMenuFeedbackHint,
                    onTap: () =>
                        _push(context, FeedbackPage(sender: scope.feedback!)),
                  ),
                SettingsRow(
                  key: const Key('settings-about'),
                  icon: Icons.info,
                  color: SettingsColors.grey,
                  title: l.settingsMenuAbout,
                  subtitle: l.settingsMenuAboutHint,
                  onTap: () => _push(context, const AboutPage()),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
