import 'package:flutter/material.dart';

import 'settings_store.dart';

/// Theme and language choices, remembered through a [SettingsStore].
class SettingsController extends ChangeNotifier {
  SettingsController({SettingsStore? store}) : _store = store;

  final SettingsStore? _store;
  ThemeMode _themeMode = ThemeMode.system;
  Locale? _locale;

  ThemeMode get themeMode => _themeMode;

  /// Null means "follow the system language".
  Locale? get locale => _locale;

  /// Reads the saved choices. Unknown values are ignored.
  Future<void> load() async {
    final data = await _store?.load() ?? const <String, Object?>{};
    final mode = ThemeMode.values.where((m) => m.name == data['theme']);
    if (mode.isNotEmpty) _themeMode = mode.first;
    final lang = data['language'];
    if (lang == 'en' || lang == 'bn') _locale = Locale(lang as String);
    notifyListeners();
  }

  void _save() {
    final store = _store;
    if (store == null) return;
    store.save(<String, Object?>{
      'theme': _themeMode.name,
      'language': _locale?.languageCode,
    });
  }

  void setThemeMode(ThemeMode mode) {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    _save();
  }

  void setLocale(Locale? locale) {
    if (locale == _locale) return;
    _locale = locale;
    notifyListeners();
    _save();
  }
}
