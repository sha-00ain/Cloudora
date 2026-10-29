import 'package:flutter/material.dart';

import '../../app/app_config.dart';
import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../l10n/app_localizations.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = AppScope.of(context).settings;

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final language = settings.locale?.languageCode;
        return ListView(
          padding: const EdgeInsets.all(Gaps.lg),
          children: [
            Text(l.settingsTitle, style: theme.textTheme.headlineSmall),
            const SizedBox(height: Gaps.lg),
            Text(l.themeLabel, style: theme.textTheme.titleSmall),
            const SizedBox(height: Gaps.sm),
            SegmentedButton<ThemeMode>(
              segments: [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text(l.themeSystem),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text(l.themeLight),
                ),
                ButtonSegment(value: ThemeMode.dark, label: Text(l.themeDark)),
              ],
              selected: {settings.themeMode},
              onSelectionChanged: (s) => settings.setThemeMode(s.first),
            ),
            const SizedBox(height: Gaps.lg),
            Text(l.languageLabel, style: theme.textTheme.titleSmall),
            const SizedBox(height: Gaps.sm),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'en', label: Text(l.languageEnglish)),
                ButtonSegment(value: 'bn', label: Text(l.languageBangla)),
              ],
              emptySelectionAllowed: true,
              selected: {?language},
              onSelectionChanged: (s) => settings.setLocale(
                s.isEmpty ? null : Locale(s.first),
              ),
            ),
            const SizedBox(height: Gaps.sm),
            Text(l.settingsNotSaved, style: theme.textTheme.bodySmall),
            const SizedBox(height: Gaps.xl),
            Text(l.privacyTitle, style: theme.textTheme.titleSmall),
            const SizedBox(height: Gaps.sm),
            Text(l.privacyBody),
            const SizedBox(height: Gaps.xl),
            Text(l.aboutTitle, style: theme.textTheme.titleSmall),
            const SizedBox(height: Gaps.sm),
            Text('${l.appName} · ${l.versionLabel(AppConfig.appVersion)}'),
            const SizedBox(height: Gaps.xs),
            Text(l.disclosureBody, style: theme.textTheme.bodySmall),
          ],
        );
      },
    );
  }
}
