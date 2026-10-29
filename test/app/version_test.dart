import 'dart:io';

import 'package:cloudora/app/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AppConfig default version matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull);
    expect(AppConfig.appVersion, match!.group(1));
  });

  test('no Telegram credentials are compiled into the default build', () {
    expect(AppConfig.telegramApiId, 0);
    expect(AppConfig.telegramApiHash, isEmpty);
  });
}
