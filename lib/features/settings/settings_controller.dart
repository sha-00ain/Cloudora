import 'package:flutter/material.dart';

/// Theme and language choices. Held in memory only for now; persistence
/// arrives with the local database in a later phase (the UI says so).
class SettingsController extends ChangeNotifier {
  ThemeMode _themeMode = ThemeMode.system;
  Locale? _locale;

  ThemeMode get themeMode => _themeMode;

  /// Null means "follow the system language".
  Locale? get locale => _locale;

  void setThemeMode(ThemeMode mode) {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
  }

  void setLocale(Locale? locale) {
    if (locale == _locale) return;
    _locale = locale;
    notifyListeners();
  }
}
