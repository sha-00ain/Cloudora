import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Sizes that follow the platform's own conventions, decided by the target
/// platform (not the window width): touch-first on phones, compact and
/// pointer-first on desktop.
///
/// Material guidance: touch targets 48dp on mobile; desktop controls are
/// denser (about 36-40dp) because a mouse is precise.
final class PlatformMetrics {
  const PlatformMetrics._({
    required this.isDesktop,
    required this.buttonHeight,
    required this.minTouchTarget,
    required this.cardWidth,
    required this.cardHeight,
    required this.recentWidth,
    required this.recentHeight,
    required this.visualDensity,
    required this.listTilePadding,
  });

  /// Phone / tablet (Android, iOS).
  static const PlatformMetrics mobile = PlatformMetrics._(
    isDesktop: false,
    buttonHeight: 48,
    minTouchTarget: 48,
    cardWidth: 168,
    cardHeight: 96,
    recentWidth: 128,
    recentHeight: 150,
    visualDensity: VisualDensity.standard,
    listTilePadding: 4,
  );

  /// Windows / Linux / macOS.
  static const PlatformMetrics desktop = PlatformMetrics._(
    isDesktop: true,
    buttonHeight: 40,
    minTouchTarget: 32,
    cardWidth: 200,
    cardHeight: 76,
    recentWidth: 144,
    recentHeight: 158,
    visualDensity: VisualDensity.compact,
    listTilePadding: 0,
  );

  final bool isDesktop;

  /// Height of filled/outlined/text buttons.
  final double buttonHeight;

  /// Smallest interactive target.
  final double minTouchTarget;

  /// Drive category card (maximum cross-axis extent and fixed height).
  final double cardWidth;
  final double cardHeight;

  /// "Recent" strip thumbnails.
  final double recentWidth;
  final double recentHeight;

  final VisualDensity visualDensity;
  final double listTilePadding;

  /// Metrics for a platform. Android and iOS are mobile; everything else is
  /// desktop.
  static PlatformMetrics forPlatform(TargetPlatform platform) {
    switch (platform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
      case TargetPlatform.fuchsia:
        return mobile;
      case TargetPlatform.windows:
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
        return desktop;
    }
  }

  /// Metrics for the platform this build runs on.
  static PlatformMetrics get current => forPlatform(defaultTargetPlatform);

  /// Metrics for the platform of the nearest [Theme].
  static PlatformMetrics of(BuildContext context) =>
      forPlatform(Theme.of(context).platform);
}
