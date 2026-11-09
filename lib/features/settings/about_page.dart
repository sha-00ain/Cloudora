import 'package:flutter/material.dart';

import '../../app/app_config.dart';
import '../../app/app_edition.dart';
import '../../l10n/app_localizations.dart';
import 'settings_widgets.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SettingsSubPage(
      title: l.aboutPageTitle,
      children: [
        SettingsGroup(
          children: [
            ListTile(
              title: Text(AppEdition.current.title),
              subtitle: Text(l.versionLabel(AppConfig.appVersion)),
            ),
          ],
        ),
        SettingsGroup(
          title: l.privacyTitle,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l.privacyBody),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(l.disclosureBody, style: theme.textTheme.bodySmall),
        ),
      ],
    );
  }
}
