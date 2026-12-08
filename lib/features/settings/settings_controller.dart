import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../data/io/screen_protection.dart';
import 'settings_store.dart';

/// Theme and language choices, remembered through a [SettingsStore].
class SettingsController extends ChangeNotifier {
  SettingsController({SettingsStore? store, ScreenProtection? protection})
    : _store = store,
      _protection = protection;

  final SettingsStore? _store;
  final ScreenProtection? _protection;
  bool _blockScreenshots = false;
  bool _lowData = false;
  bool _welcomeSeen = false;

  /// The first-launch welcome dialog is due: only when preferences can be
  /// saved, so it can never come back on every launch.
  bool get showWelcome => _store != null && _loaded && !_welcomeSeen;
  bool _loaded = false;

  /// Remembers that the welcome dialog was shown and dismissed.
  void markWelcomeSeen() {
    if (_welcomeSeen) return;
    _welcomeSeen = true;
    notifyListeners();
    _save();
  }

  /// Low-data mode was switched on (the real switch lives in the Telegram account).
  bool get lowData => _lowData;

  void setLowData(bool value) {
    if (value == _lowData) return;
    _lowData = value;
    notifyListeners();
    _save();
  }

  /// Hide the app from screenshots and the recent-apps preview (Android).
  bool get blockScreenshots => _blockScreenshots;
  ThemeMode _themeMode = ThemeMode.system;
  Locale? _locale;
  bool _amoled = false;
  double _textScale = 1;
  int? _accent;

  /// Pure black background in the dark theme.
  bool get amoled => _amoled;

  /// The chosen accent colour, or null for the app's own colour. Saved as an
  /// index into [CloudoraTheme.accents] so a bad value can never break the theme.
  Color? get accent {
    final i = _accent;
    return i == null || i < 0 || i >= CloudoraTheme.accents.length
        ? null
        : CloudoraTheme.accents[i];
  }

  int? get accentIndex => _accent;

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
    _blockScreenshots = data['blockScreenshots'] == true;
    _lowData = data['lowData'] == true;
    // Settings saved by an older version mean an existing install: no welcome.
    _welcomeSeen =
        data['welcomeSeen'] == true ||
        (data.isNotEmpty && !data.containsKey('welcomeSeen'));
    _loaded = true;
    if (_blockScreenshots) await _protection?.setSecure(true);
    final a = data['accent'];
    _accent = a is int && a >= 0 && a < CloudoraTheme.accents.length ? a : null;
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
      'accent': _accent,
      'blockScreenshots': _blockScreenshots,
      'lowData': _lowData,
      'welcomeSeen': _welcomeSeen,
    });
  }

  void setThemeMode(ThemeMode mode) {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    _save();
  }

  /// Picks an accent colour by index; null goes back to the default.
  void setAccent(int? index) {
    if (index != null && (index < 0 || index >= CloudoraTheme.accents.length)) {
      return;
    }
    if (index == _accent) return;
    _accent = index;
    notifyListeners();
    _save();
  }

  /// Turns the screenshot block on or off. If the native side refuses, the
  /// setting is not changed, so the switch never shows a protection that is
  /// not active.
  Future<bool> setBlockScreenshots(bool value) async {
    if (value == _blockScreenshots) return true;
    final p = _protection;
    if (p != null && !await p.setSecure(value)) return false;
    _blockScreenshots = value;
    notifyListeners();
    _save();
    return true;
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
