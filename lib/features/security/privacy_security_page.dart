import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../l10n/app_localizations.dart';
import '../privacy/privacy_page.dart';
import '../settings/settings_widgets.dart';
import 'blocked_users_page.dart';
import 'passcode_page.dart';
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
      ],
    );
  }
}
