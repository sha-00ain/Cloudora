import 'dart:io';

import 'package:cloudora/app/theme/cloudora_theme.dart';
import 'package:cloudora/features/settings/settings_controller.dart';
import 'package:cloudora/features/settings/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore implements SettingsStore {
  Map<String, Object?> data = {};
  var saves = 0;

  @override
  Future<Map<String, Object?>> load() async => data;

  @override
  Future<void> save(Map<String, Object?> values) async {
    saves++;
    data = Map.of(values);
  }
}

void main() {
  test('choices are saved and restored', () async {
    final store = _MemoryStore();
    final a = SettingsController(store: store)
      ..setThemeMode(ThemeMode.dark)
      ..setLocale(const Locale('bn'));
    expect(store.saves, 2);
    final b = SettingsController(store: store);
    await b.load();
    expect(b.themeMode, ThemeMode.dark);
    expect(b.locale, const Locale('bn'));
    a.dispose();
    b.dispose();
  });

  test('unknown or corrupt saved values are ignored', () async {
    final store = _MemoryStore()..data = {'theme': 'neon', 'language': 'xx'};
    final c = SettingsController(store: store);
    await c.load();
    expect(c.themeMode, ThemeMode.system);
    expect(c.locale, isNull);
    c.dispose();
  });

  test('setting the same value does not write again', () {
    final store = _MemoryStore();
    final c = SettingsController(store: store)..setThemeMode(ThemeMode.system);
    expect(store.saves, 0);
    c.dispose();
  });

  test('FileSettingsStore round-trips and survives garbage', () async {
    final dir = await Directory.systemTemp.createTemp('cloudora-settings');
    addTearDown(() => dir.delete(recursive: true));
    final store = FileSettingsStore('${dir.path}/sub/settings.json');
    expect(await store.load(), isEmpty);
    await store.save({'theme': 'light', 'language': null});
    expect((await store.load())['theme'], 'light');
    await File('${dir.path}/sub/settings.json').writeAsString('{not json');
    expect(await store.load(), isEmpty);
  });

  test('true black and text size are saved, restored and validated', () async {
    final store = _MemoryStore();
    final a = SettingsController(store: store)
      ..setAmoled(true)
      ..setTextScale(1.15)
      ..setTextScale(2.5); // not an allowed step: ignored
    expect(a.textScale, 1.15);
    final b = SettingsController(store: store);
    await b.load();
    expect(b.amoled, isTrue);
    expect(b.textScale, 1.15);
    a.dispose();
    b.dispose();
    final bad = _MemoryStore()..data = {'textScale': 9, 'amoled': 'yes'};
    final c = SettingsController(store: bad);
    await c.load();
    expect(c.textScale, 1.0);
    expect(c.amoled, isFalse);
    c.dispose();
  });

  test('the accent colour is saved, validated and can be reset', () async {
    final store = _MemoryStore();
    final a = SettingsController(store: store);
    expect(a.accent, isNull);
    a.setAccent(3);
    expect(a.accent, CloudoraTheme.accents[3]);
    a.setAccent(99); // not a palette index: ignored
    a.setAccent(-1);
    expect(a.accentIndex, 3);
    final b = SettingsController(store: store);
    await b.load();
    expect(b.accentIndex, 3);
    b.setAccent(null);
    expect(b.accent, isNull);
    a.dispose();
    b.dispose();
    final bad = _MemoryStore()..data = {'accent': 42};
    final c = SettingsController(store: bad);
    await c.load();
    expect(c.accent, isNull);
    c.dispose();
  });

  test('every accent builds a usable theme', () {
    for (final color in CloudoraTheme.accents) {
      expect(
        CloudoraTheme.light(accent: color).colorScheme.primary,
        isNot(Colors.transparent),
      );
      expect(
        CloudoraTheme.dark(accent: color, amoled: true).scaffoldBackgroundColor,
        Colors.black,
      );
    }
  });
}
