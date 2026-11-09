import 'package:cloudora/app/theme/platform_metrics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('phones use touch-first metrics', () {
    for (final p in [TargetPlatform.android, TargetPlatform.iOS]) {
      final m = PlatformMetrics.forPlatform(p);
      expect(m.isDesktop, isFalse);
      expect(m.buttonHeight, 48);
      expect(m.minTouchTarget, greaterThanOrEqualTo(48));
    }
  });

  test('desktop uses compact pointer metrics', () {
    for (final p in [
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    ]) {
      final m = PlatformMetrics.forPlatform(p);
      expect(m.isDesktop, isTrue);
      expect(m.buttonHeight, lessThan(48));
      expect(m.visualDensity.horizontal, lessThan(0));
    }
  });
}
