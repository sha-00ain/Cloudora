import 'package:flutter/material.dart';

import '../../app/app_edition.dart';
import '../../l10n/app_localizations.dart';
import '../branding/app_version.dart';
import '../branding/branding.dart';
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
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const AethryonLogo(size: 72),
                  const SizedBox(width: 16),
                  const Expanded(child: BrandCredits(center: false)),
                ],
              ),
            ),
            ListTile(
              key: const Key('about-version'),
              title: Text(AppEdition.current.title),
              subtitle: AppVersionText(style: theme.textTheme.bodyMedium),
            ),
            ListTile(
              key: const Key('about-get-in-touch'),
              leading: const Icon(Icons.mail_outline),
              title: Text(l.aboutGetInTouch),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => openAppLink(context, AppLink.getInTouch),
            ),
            ListTile(
              key: const Key('about-support'),
              leading: const Icon(Icons.favorite_border),
              title: Text(l.aboutSupport),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => openAppLink(context, AppLink.support),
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
