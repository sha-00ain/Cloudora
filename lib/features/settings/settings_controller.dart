import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../app/theme/theme_presets.dart';
import '../../domain/chat/jalali.dart';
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
  bool _ghostNoRead = false;
  bool _ghostNoTyping = false;
  bool _noLinkPreview = false;
  bool _keepDeleted = false;
  bool _streamerMode = false;
  bool _unreadFirst = false;
  int _chatBackground = 0;
  bool _bubbleFree = false;
  int _themePreset = 0;
  bool _autoTranslate = false;
  bool _doubleTapReply = false;
  bool _invertSwipe = false;
  bool _autoSwitchProxy = false;
  Set<int> _localPins = <int>{};
  Set<String> _vaultDrive = <String>{};
  final Map<String, Object> _prefs = <String, Object>{};

  /// A simple on/off preference (Telegram-style options kept on this device).
  bool flag(String key, {bool fallback = false}) {
    final v = _prefs[key];
    return v is bool ? v : fallback;
  }

  /// A whole-number preference (slider positions, list choices).
  int number(String key, {int fallback = 0}) {
    final v = _prefs[key];
    return v is int ? v : fallback;
  }

  /// A text preference (language codes, unit choices).
  String text(String key, {String fallback = ''}) {
    final v = _prefs[key];
    return v is String ? v : fallback;
  }

  /// Stores a bool, int or String preference.
  void setPref(String key, Object value) =>
      _flag(() => _prefs[key] = value, _prefs[key] != value);

  /// Removes the preferences whose names start with [prefix] (a "reset").
  void resetPrefs(String prefix) {
    final keys = [
      for (final k in _prefs.keys)
        if (k.startsWith(prefix)) k,
    ];
    _flag(() => keys.forEach(_prefs.remove), keys.isNotEmpty);
  }

  Set<String> _vaultGallery = <String>{};
  bool _persianCalendar = false;
  int _fontFamily = 0;
  List<String> _replacements = const [];

  /// Drive file ids hidden in the Vault.
  Set<String> get vaultDrive => _vaultDrive;

  /// Gallery items (by backup key) hidden in the Vault.
  Set<String> get vaultGallery => _vaultGallery;

  void vaultHideDrive(Iterable<String> ids) =>
      _flag(() => _vaultDrive = {..._vaultDrive, ...ids}, ids.isNotEmpty);

  void vaultShowDrive(Iterable<String> ids) => _flag(
    () => _vaultDrive = _vaultDrive.difference(ids.toSet()),
    ids.isNotEmpty,
  );

  void vaultHideGallery(Iterable<String> keys) =>
      _flag(() => _vaultGallery = {..._vaultGallery, ...keys}, keys.isNotEmpty);

  void vaultShowGallery(Iterable<String> keys) => _flag(
    () => _vaultGallery = _vaultGallery.difference(keys.toSet()),
    keys.isNotEmpty,
  );

  /// Chats pinned on this device beyond Telegram's own pin limit.
  Set<int> get localPins => _localPins;

  void setLocalPins(Set<int> ids) =>
      _flag(() => _localPins = Set.of(ids), true);

  /// Double-tap a message to reply to it.
  bool get doubleTapReply => _doubleTapReply;

  /// Swipe a message to the left (instead of the right) to reply.
  bool get invertSwipe => _invertSwipe;

  /// Switch to another saved proxy when Telegram cannot connect.
  bool get autoSwitchProxy => _autoSwitchProxy;

  void setDoubleTapReply(bool v) =>
      _flag(() => _doubleTapReply = v, _doubleTapReply != v);

  void setInvertSwipe(bool v) =>
      _flag(() => _invertSwipe = v, _invertSwipe != v);

  void setAutoSwitchProxy(bool v) =>
      _flag(() => _autoSwitchProxy = v, _autoSwitchProxy != v);

  /// Incoming messages are translated into the app language automatically.
  bool get autoTranslate => _autoTranslate;

  void setAutoTranslate(bool v) =>
      _flag(() => _autoTranslate = v, _autoTranslate != v);

  /// The look chosen in Appearance (Telegram, anime, hacker, …).
  ThemePreset get themePreset => ThemePreset.values[_themePreset];

  void setThemePreset(ThemePreset p) =>
      _flag(() => _themePreset = p.index, _themePreset != p.index);

  /// Messages shown as plain lines without a coloured bubble.
  bool get bubbleFree => _bubbleFree;

  /// Dates in chats use the Persian (Solar Hijri) calendar.
  bool get persianCalendar => _persianCalendar;

  /// Index into [fontFamilies]; 0 is the app's own font.
  int get fontFamily => _fontFamily;

  /// Font choices: label key, family (null = default).
  static const fontFamilies = <String?>[null, 'serif', 'monospace'];

  /// Text replacer rules, each `from=>to`, applied to messages as they are sent.
  List<String> get replacements => _replacements;

  void setBubbleFree(bool v) => _flag(() => _bubbleFree = v, _bubbleFree != v);

  void setPersianCalendar(bool v) => _flag(() {
    _persianCalendar = v;
    DateStyle.persian = v;
  }, _persianCalendar != v);

  void setFontFamily(int i) {
    if (i < 0 || i >= fontFamilies.length) return;
    _flag(() => _fontFamily = i, _fontFamily != i);
  }

  void setReplacements(List<String> rules) {
    final clean = [
      for (final r in rules)
        if (r.contains('=>') && r.split('=>').first.isNotEmpty) r,
    ];
    _flag(() => _replacements = List.unmodifiable(clean), true);
  }

  /// Applies the text replacer rules to [text].
  String applyReplacements(String text) {
    var out = text;
    for (final r in _replacements) {
      final i = r.indexOf('=>');
      if (i <= 0) continue;
      out = out.replaceAll(r.substring(0, i), r.substring(i + 2));
    }
    return out;
  }

  /// Ghost mode: do not tell others that their messages were read.
  bool get ghostNoRead => _ghostNoRead;

  /// Ghost mode: do not show "typing…" to the other side.
  bool get ghostNoTyping => _ghostNoTyping;

  /// Send messages without a link preview card.
  bool get noLinkPreview => _noLinkPreview;

  /// Messages deleted by others stay visible (marked) while the chat is open.
  bool get keepDeleted => _keepDeleted;

  /// Streamer mode: hide phone numbers on screen.
  bool get streamerMode => _streamerMode;

  /// Chats with unread messages first in the list.
  bool get unreadFirst => _unreadFirst;

  /// Index into [chatBackgrounds]; 0 is the plain theme background.
  int get chatBackground => _chatBackground;

  /// Backgrounds for the chat area (ARGB), index 0 means none.
  static const chatBackgrounds = <int>[
    0,
    0xFFE3F2FD,
    0xFFE8F5E9,
    0xFFFFF3E0,
    0xFFF3E5F5,
    0xFF263238,
    0xFF1B2A41,
    0xFF2D1B3D,
  ];

  void setGhostNoRead(bool v) =>
      _flag(() => _ghostNoRead = v, _ghostNoRead != v);

  void setGhostNoTyping(bool v) =>
      _flag(() => _ghostNoTyping = v, _ghostNoTyping != v);

  void setKeepDeleted(bool v) =>
      _flag(() => _keepDeleted = v, _keepDeleted != v);

  void setNoLinkPreview(bool v) =>
      _flag(() => _noLinkPreview = v, _noLinkPreview != v);

  void setStreamerMode(bool v) =>
      _flag(() => _streamerMode = v, _streamerMode != v);

  void setUnreadFirst(bool v) =>
      _flag(() => _unreadFirst = v, _unreadFirst != v);

  void setChatBackground(int i) {
    if (i < 0 || i >= chatBackgrounds.length) return;
    _flag(() => _chatBackground = i, _chatBackground != i);
  }

  void _flag(void Function() change, bool changed) {
    if (!changed) return;
    change();
    notifyListeners();
    _save();
  }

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
    _ghostNoRead = data['ghostNoRead'] == true;
    _ghostNoTyping = data['ghostNoTyping'] == true;
    _noLinkPreview = data['noLinkPreview'] == true;
    _keepDeleted = data['keepDeleted'] == true;
    _streamerMode = data['streamerMode'] == true;
    _unreadFirst = data['unreadFirst'] == true;
    final bg = data['chatBackground'];
    _chatBackground = bg is int && bg >= 0 && bg < chatBackgrounds.length
        ? bg
        : 0;
    final pins = data['localPins'];
    _localPins = pins is List
        ? {
            for (final x in pins)
              if (x is int) x,
          }
        : <int>{};
    final prefs = data['prefs'];
    _prefs.clear();
    if (prefs is Map) {
      for (final e in prefs.entries) {
        final v = e.value;
        if (e.key is String && (v is bool || v is int || v is String)) {
          _prefs[e.key as String] = v as Object;
        }
      }
    }
    final vd = data['vaultDrive'];
    _vaultDrive = vd is List
        ? {
            for (final x in vd)
              if (x is String) x,
          }
        : <String>{};
    final vg = data['vaultGallery'];
    _vaultGallery = vg is List
        ? {
            for (final x in vg)
              if (x is String) x,
          }
        : <String>{};
    _autoTranslate = data['autoTranslate'] == true;
    _doubleTapReply = data['doubleTapReply'] == true;
    _invertSwipe = data['invertSwipe'] == true;
    _autoSwitchProxy = data['autoSwitchProxy'] == true;
    final tp = data['themePreset'];
    _themePreset = tp is int && tp >= 0 && tp < ThemePreset.values.length
        ? tp
        : 0;
    _bubbleFree = data['bubbleFree'] == true;
    _persianCalendar = data['persianCalendar'] == true;
    DateStyle.persian = _persianCalendar;
    final ff = data['fontFamily'];
    _fontFamily = ff is int && ff >= 0 && ff < fontFamilies.length ? ff : 0;
    final rep = data['replacements'];
    _replacements = rep is List
        ? [
            for (final r in rep)
              if (r is String) r,
          ]
        : const [];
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
      'ghostNoRead': _ghostNoRead,
      'ghostNoTyping': _ghostNoTyping,
      'noLinkPreview': _noLinkPreview,
      'keepDeleted': _keepDeleted,
      'streamerMode': _streamerMode,
      'unreadFirst': _unreadFirst,
      'chatBackground': _chatBackground,
      'bubbleFree': _bubbleFree,
      'themePreset': _themePreset,
      'autoTranslate': _autoTranslate,
      'doubleTapReply': _doubleTapReply,
      'invertSwipe': _invertSwipe,
      'autoSwitchProxy': _autoSwitchProxy,
      'localPins': _localPins.toList(),
      'prefs': _prefs,
      'vaultDrive': _vaultDrive.toList(),
      'vaultGallery': _vaultGallery.toList(),
      'persianCalendar': _persianCalendar,
      'fontFamily': _fontFamily,
      'replacements': _replacements,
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

/// Hides the middle of a phone number (streamer mode).
String maskPhone(String phone) {
  if (phone.length <= 4) return phone;
  final keep = phone.length > 6 ? 3 : 1;
  final head = phone.substring(0, phone.startsWith('+') ? keep + 1 : keep);
  final tail = phone.substring(phone.length - 2);
  return '$head${'•' * (phone.length - head.length - 2)}$tail';
}
