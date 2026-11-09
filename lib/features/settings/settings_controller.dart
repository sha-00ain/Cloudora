import 'package:flutter/material.dart';

import 'settings_store.dart';

/// Theme and language choices, remembered through a [SettingsStore].
class SettingsController extends ChangeNotifier {
  SettingsController({SettingsStore? store}) : _store = store;

  final SettingsStore? _store;
  ThemeMode _themeMode = ThemeMode.system;
  Locale? _locale;
  bool _amoled = false;
  double _textScale = 1;

  /// Pure black background in the dark theme.
  bool get amoled => _amoled;

  /// Multiplier for all text: one of [textScales].
  double get textScale => _textScale;

  static const textScales = [0.85, 1.0, 1.15, 1.3];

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
    _amoled = data['amoled'] == true;
    final scale = data['textScale'];
    if (scale is num && textScales.contains(scale.toDouble())) {
      _textScale = scale.toDouble();
    }
    notifyListeners();
  }

  void _save() {
    final store = _store;
    if (store == null) return;
    store.save(<String, Object?>{
      'theme': _themeMode.name,
      'language': _locale?.languageCode,
      'amoled': _amoled,
      'textScale': _textScale,
    });
  }

  void setThemeMode(ThemeMode mode) {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    _save();
  }

  void setAmoled(bool value) {
    if (value == _amoled) return;
    _amoled = value;
    notifyListeners();
    _save();
  }

  void setTextScale(double value) {
    if (value == _textScale || !textScales.contains(value)) return;
    _textScale = value;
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
