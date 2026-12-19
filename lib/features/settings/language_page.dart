import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../l10n/app_localizations.dart';
import 'settings_widgets.dart';
import 'telegram_settings_pages.dart';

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
        Widget option(String? code, String label) => ListTile(
          key: Key('language-${code ?? 'system'}'),
          title: Text(label),
          trailing: code == current ? const Icon(Icons.check) : null,
          onTap: () => settings.setLocale(code == null ? null : Locale(code)),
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
            if (AppScope.of(context).chatFactory != null)
              SettingsGroup(
                children: [
                  SettingsRow(
                    key: const Key('language-translate'),
                    icon: Icons.translate,
                    color: SettingsColors.purple,
                    title: l.trTitle,
                    subtitle: l.trRowHint,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TranslateSettingsPage(),
                      ),
                    ),
                  ),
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
