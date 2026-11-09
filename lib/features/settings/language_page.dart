import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../l10n/app_localizations.dart';
import 'settings_widgets.dart';

/// App language: follow the system, English or Bangla.
class LanguagePage extends StatelessWidget {
  const LanguagePage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final settings = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final current = settings.locale?.languageCode;
        Widget option(String? code, String label) => RadioListTile<String?>(
          key: Key('language-${code ?? 'system'}'),
          title: Text(label),
          value: code,
          groupValue: current,
          onChanged: (v) => settings.setLocale(v == null ? null : Locale(v)),
        );
        return SettingsSubPage(
          title: l.settingsMenuLanguage,
          children: [
            SettingsGroup(
              children: [
                option(null, l.themeSystem),
                option('en', l.languageEnglish),
                option('bn', l.languageBangla),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Name of the language currently in use, for the menu hint.
String languageName(AppLocalizations l, String? code) => switch (code) {
  'en' => l.languageEnglish,
  'bn' => l.languageBangla,
  _ => l.themeSystem,
};
