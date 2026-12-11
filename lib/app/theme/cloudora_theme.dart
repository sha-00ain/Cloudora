import 'package:flutter/material.dart';

import '../app_edition.dart';
import 'platform_metrics.dart';

/// Spacing scale (logical pixels).
abstract final class Gaps {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

/// Corner radii.
abstract final class Radii {
  static const double control = 12;
  static const double card = 16;
}

/// Cloudora design tokens. Restrained deep-teal palette with a warm amber
/// accent; no custom fonts or images, to keep the app light.
abstract final class CloudoraTheme {
  /// Cloudora Drive keeps the deep teal; Cloudora (Drive + Chat) is indigo,
  /// so the two apps are told apart at a glance.
  static const Color driveSeed = Color(0xFF0B7A75);
  static const Color fullSeed = Color(0xFF4F46E5);

  static Color get seed =>
      AppEdition.current.hasChat ? fullSeed : driveSeed;

  /// Accent colours the user can pick instead of the edition's own colour.
  static const accents = <Color>[
    Color(0xFF0B7A75), // teal
    Color(0xFF4F46E5), // indigo
    Color(0xFF2563EB), // blue
    Color(0xFF16A34A), // green
    Color(0xFFD97706), // amber
    Color(0xFFE11D48), // rose
    Color(0xFF7C3AED), // violet
    Color(0xFF0891B2), // cyan
    Color(0xFFDB2777), // pink
    Color(0xFFEA580C), // orange
    Color(0xFF65A30D), // lime
    Color(0xFF9333EA), // purple
    Color(0xFF0D9488), // sea
    Color(0xFFB45309), // bronze
    Color(0xFF475569), // slate
    Color(0xFFDC2626), // red
  ];

  /// [highContrast] is used when the OS asks for higher contrast.
  static ThemeData light({bool highContrast = false, Color? accent}) =>
      _build(Brightness.light, highContrast, false, accent);

  /// [amoled] uses a pure black background (saves power on OLED screens).
  static ThemeData dark({
    bool highContrast = false,
    bool amoled = false,
    Color? accent,
  }) => _build(Brightness.dark, highContrast, amoled, accent);

  static ThemeData _build(
    Brightness brightness,
    bool highContrast,
    bool amoled,
    Color? accent,
  ) {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent ?? seed,
      brightness: brightness,
      tertiary: AppEdition.current.hasChat
          ? const Color(0xFFE11D74)
          : const Color(0xFFC77D1A),
      contrastLevel: highContrast ? 1.0 : 0.0,
    );
    final metrics = PlatformMetrics.current;
    final buttonSize = Size(metrics.buttonHeight, metrics.buttonHeight);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.control),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      visualDensity: metrics.visualDensity,
      scaffoldBackgroundColor: amoled ? Colors.black : scheme.surface,
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.card),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonSize,
          shape: shape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonSize,
          shape: shape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: buttonSize),
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      listTileTheme: ListTileThemeData(
        selectedTileColor: scheme.secondaryContainer.withValues(alpha: 0.5),
        minVerticalPadding: metrics.listTilePadding,
      ),
      focusColor: scheme.primary.withValues(alpha: 0.16),
    );
  }
}
