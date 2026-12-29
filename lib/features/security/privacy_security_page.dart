import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/security/security_gateway.dart';
import '../../l10n/app_localizations.dart';
import '../privacy/privacy_page.dart';
import '../privacy/safety_pages.dart';
import '../settings/settings_widgets.dart';
import 'account_tools_section.dart';
import 'blocked_users_page.dart';
import 'data_controls_page.dart';
import 'notification_scopes_page.dart';
import 'passcode_page.dart';
import 'proxy_page.dart';
import 'two_step_page.dart';

/// Hub of everything privacy and security, like Telegram's page of the same
/// name.
class PrivacySecurityPage extends StatelessWidget {
  const PrivacySecurityPage({super.key});

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scope = AppScope.of(context);
    final security = scope.securityFactory;
    final passcode = scope.passcode;
    return SettingsSubPage(
      title: l.settingsMenuPrivacy,
      children: [
        if (scope.privacyFactory != null || security != null)
          SettingsGroup(
            title: l.securityGroupPrivacy,
            children: [
              if (scope.privacyFactory != null)
                SettingsRow(
                  key: const Key('security-privacy-rules'),
                  icon: Icons.visibility_outlined,
                  color: SettingsColors.blue,
                  title: l.securityPrivacyRules,
                  subtitle: l.securityPrivacyRulesHint,
                  onTap: () => _push(
                    context,
                    PrivacyPage(gateway: scope.privacyFactory!()),
                  ),
                ),
              if (security != null)
                SettingsRow(
                  key: const Key('security-blocked'),
                  icon: Icons.block,
                  color: SettingsColors.red,
                  title: l.securityBlocked,
                  onTap: () =>
                      _push(context, BlockedUsersPage(gateway: security())),
                ),
            ],
          ),
        SettingsGroup(
          title: l.securityGroupSecurity,
          children: [
            if (security != null)
              SettingsRow(
                key: const Key('security-two-step'),
                icon: Icons.password,
                color: SettingsColors.green,
                title: l.securityTwoStep,
                onTap: () => _push(context, TwoStepPage(gateway: security())),
              ),
            if (scope.chatFactory != null)
              SettingsRow(
                key: const Key('security-data'),
                icon: Icons.data_saver_on_outlined,
                color: SettingsColors.red,
                title: l.dataControlsTitle,
                onTap: () => _push(
                  context,
                  DataControlsPage(gatewayFactory: scope.chatFactory!),
                ),
              ),
            if (scope.chatFactory != null)
              SettingsRow(
                key: const Key('security-scopes'),
                icon: Icons.notifications_outlined,
                color: SettingsColors.red,
                title: l.scopeTitle,
                onTap: () => _push(
                  context,
                  NotificationScopesPage(gatewayFactory: scope.chatFactory!),
                ),
              ),
            if (security != null)
              SettingsRow(
                key: const Key('security-proxy'),
                icon: Icons.vpn_lock_outlined,
                color: SettingsColors.blue,
                title: l.proxyTitle,
                onTap: () => _push(context, ProxyPage(gateway: security())),
              ),
            // Messaging-only switches: the Drive edition has no chats.
            if (scope.chatFactory != null)
              ListenableBuilder(
                listenable: scope.settings,
                builder: (context, _) => Column(
                  children: [
                    SwitchListTile(
                      key: const Key('ghost-no-read'),
                      secondary: const Icon(Icons.visibility_off_outlined),
                      title: Text(l.ghostNoRead),
                      subtitle: Text(l.ghostNoReadNote),
                      value: scope.settings.ghostNoRead,
                      onChanged: scope.settings.setGhostNoRead,
                    ),
                    SwitchListTile(
                      key: const Key('ghost-no-typing'),
                      secondary: const Icon(Icons.keyboard_alt_outlined),
                      title: Text(l.ghostNoTyping),
                      subtitle: Text(l.ghostNoTypingNote),
                      value: scope.settings.ghostNoTyping,
                      onChanged: scope.settings.setGhostNoTyping,
                    ),
                    SwitchListTile(
                      key: const Key('no-link-preview'),
                      secondary: const Icon(Icons.link_off),
                      title: Text(l.noLinkPreview),
                      subtitle: Text(l.noLinkPreviewNote),
                      value: scope.settings.noLinkPreview,
                      onChanged: scope.settings.setNoLinkPreview,
                    ),
                    SwitchListTile(
                      key: const Key('keep-deleted'),
                      secondary: const Icon(Icons.history_toggle_off),
                      title: Text(l.keepDeleted),
                      subtitle: Text(l.keepDeletedNote),
                      value: scope.settings.keepDeleted,
                      onChanged: scope.settings.setKeepDeleted,
                    ),
                    SwitchListTile(
                      key: const Key('streamer-mode'),
                      secondary: const Icon(Icons.live_tv_outlined),
                      title: Text(l.streamerMode),
                      subtitle: Text(l.streamerModeNote),
                      value: scope.settings.streamerMode,
                      onChanged: scope.settings.setStreamerMode,
                    ),
                  ],
                ),
              ),
            if (defaultTargetPlatform == TargetPlatform.android)
              ListenableBuilder(
                listenable: scope.settings,
                builder: (context, _) => SwitchListTile(
                  key: const Key('security-block-screenshots'),
                  secondary: const Icon(Icons.screenshot_monitor_outlined),
                  title: Text(l.screenBlockTitle),
                  subtitle: Text(l.screenBlockNote),
                  value: scope.settings.blockScreenshots,
                  onChanged: (v) async {
                    final messenger = ScaffoldMessenger.of(context);
                    if (!await scope.settings.setBlockScreenshots(v)) {
                      messenger.showSnackBar(
                        SnackBar(content: Text(l.screenBlockFailed)),
                      );
                    }
                  },
                ),
              ),
            SettingsRow(
              key: const Key('security-parental'),
              icon: Icons.family_restroom,
              color: SettingsColors.green,
              title: l.parentalTitle,
              subtitle: ParentalControl(scope.settings).on
                  ? l.securityOn
                  : l.securityOff,
              onTap: () => _push(context, const ParentalPage()),
            ),
            SettingsRow(
              key: const Key('security-sos'),
              icon: Icons.sos,
              color: SettingsColors.red,
              title: l.sosTitle,
              onTap: () => _push(context, const EmergencyPage()),
            ),
            if (passcode != null)
              ListenableBuilder(
                listenable: passcode,
                builder: (context, _) => SettingsRow(
                  key: const Key('security-passcode'),
                  icon: Icons.lock_outline,
                  color: SettingsColors.orange,
                  title: l.passcodeTitle,
                  subtitle: passcode.isSet ? l.securityOn : l.securityOff,
                  onTap: () => _push(context, PasscodePage(service: passcode)),
                ),
              ),
          ],
        ),
        if (security?.call() case final AccountToolsGateway tools)
          AccountToolsSection(tools: tools),
      ],
    );
  }
}
