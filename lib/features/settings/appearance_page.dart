import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme/cloudora_theme.dart';
import '../../l10n/app_localizations.dart';
import 'settings_controller.dart';
import 'settings_widgets.dart';

/// Theme, true-black mode and text size.
class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => SettingsSubPage(
        title: l.settingsMenuAppearance,
        children: [
          SettingsGroup(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.themeLabel, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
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
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: Text(l.themeDark),
                        ),
                      ],
                      selected: {settings.themeMode},
                      onSelectionChanged: (s) => settings.setThemeMode(s.first),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.settingsAccent, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          key: const Key('accent-default'),
                          label: Text(l.settingsAccentDefault),
                          selected: settings.accentIndex == null,
                          onSelected: (_) => settings.setAccent(null),
                        ),
                        for (var i = 0; i < CloudoraTheme.accents.length; i++)
                          Semantics(
                            label: '${l.settingsAccent} ${i + 1}',
                            selected: settings.accentIndex == i,
                            button: true,
                            child: InkWell(
                              key: Key('accent-$i'),
                              customBorder: const CircleBorder(),
                              onTap: () => settings.setAccent(i),
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: CloudoraTheme.accents[i],
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: settings.accentIndex == i
                                        ? theme.colorScheme.onSurface
                                        : Colors.transparent,
                                    width: 3,
                                  ),
                                ),
                                child: settings.accentIndex == i
                                    ? const Icon(
                                        Icons.check,
                                        color: Colors.white,
                                        size: 18,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              SwitchListTile(
                key: const Key('amoled-switch'),
                title: Text(l.settingsAmoled),
                subtitle: Text(l.settingsAmoledHint),
                value: settings.amoled,
                onChanged: settings.setAmoled,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.settingsTextSize, style: theme.textTheme.titleSmall),
                    Slider(
                      key: const Key('text-size'),
                      value: SettingsController.textScales
                          .indexOf(settings.textScale)
                          .toDouble(),
                      max: (SettingsController.textScales.length - 1)
                          .toDouble(),
                      divisions: SettingsController.textScales.length - 1,
                      label: '${(settings.textScale * 100).round()}%',
                      onChanged: (v) => settings.setTextScale(
                        SettingsController.textScales[v.round()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
