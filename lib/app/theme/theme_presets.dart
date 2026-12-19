import 'package:flutter/material.dart';

/// Ready-made looks. A preset changes colours (and for some, the font and the
/// background); the accent colour the user picked still wins over the preset's.
enum ThemePreset {
  standard(null, null, null),
  telegram(Color(0xFF3390EC), null, null),
  anime(Color(0xFFFF6FA5), null, null),
  aesthetic(Color(0xFF8E9B7A), null, null),
  hacker(Color(0xFF00E639), ThemeMode.dark, 'monospace'),
  glass(Color(0xFF38BDF8), ThemeMode.dark, null);

  const ThemePreset(this.seed, this.forcedMode, this.fontFamily);

  /// Colour the palette is made from (null: the edition's own).
  final Color? seed;

  /// Some looks only exist in one brightness.
  final ThemeMode? forcedMode;

  final String? fontFamily;

  /// Paints the surfaces of [scheme] in this look.
  ColorScheme tint(ColorScheme scheme, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    switch (this) {
      case ThemePreset.standard:
        return scheme;
      case ThemePreset.telegram:
        return dark
            ? scheme.copyWith(
                surface: const Color(0xFF212121),
                surfaceContainerLowest: const Color(0xFF181818),
                surfaceContainerLow: const Color(0xFF212121),
                surfaceContainer: const Color(0xFF2B2B2B),
                surfaceContainerHigh: const Color(0xFF2F2F2F),
                surfaceContainerHighest: const Color(0xFF383838),
                primary: const Color(0xFF8774E1),
                primaryContainer: const Color(0xFF4E3FA0),
                onPrimaryContainer: Colors.white,
              )
            : scheme.copyWith(
                surface: Colors.white,
                surfaceContainerLowest: Colors.white,
                surfaceContainerLow: const Color(0xFFF4F4F5),
                surfaceContainer: const Color(0xFFF0F2F5),
                surfaceContainerHigh: const Color(0xFFE9ECEF),
                surfaceContainerHighest: const Color(0xFFE1E5E9),
                primary: const Color(0xFF3390EC),
                primaryContainer: const Color(0xFFEFFDDE),
                onPrimaryContainer: const Color(0xFF1B2B14),
              );
      case ThemePreset.anime:
        return dark
            ? scheme.copyWith(
                surface: const Color(0xFF1E1530),
                surfaceContainerLowest: const Color(0xFF160F25),
                surfaceContainerLow: const Color(0xFF241A3A),
                surfaceContainer: const Color(0xFF2B1F45),
                surfaceContainerHigh: const Color(0xFF33254F),
                surfaceContainerHighest: const Color(0xFF3C2C5A),
                primary: const Color(0xFFFF8FBF),
              )
            : scheme.copyWith(
                surface: const Color(0xFFFFF5FA),
                surfaceContainerLowest: Colors.white,
                surfaceContainerLow: const Color(0xFFFFEAF3),
                surfaceContainer: const Color(0xFFFFE0EE),
                surfaceContainerHigh: const Color(0xFFFFD6E8),
                surfaceContainerHighest: const Color(0xFFFFCBE1),
                primary: const Color(0xFFE0457F),
              );
      case ThemePreset.aesthetic:
        return dark
            ? scheme.copyWith(
                surface: const Color(0xFF1F1B24),
                surfaceContainerLowest: const Color(0xFF18141D),
                surfaceContainerLow: const Color(0xFF25202B),
                surfaceContainer: const Color(0xFF2B2631),
                surfaceContainerHigh: const Color(0xFF332D3A),
                surfaceContainerHighest: const Color(0xFF3B3543),
                primary: const Color(0xFFC8B6E2),
              )
            : scheme.copyWith(
                surface: const Color(0xFFF7F1E8),
                surfaceContainerLowest: const Color(0xFFFFFBF5),
                surfaceContainerLow: const Color(0xFFF1E9DC),
                surfaceContainer: const Color(0xFFEBE1D1),
                surfaceContainerHigh: const Color(0xFFE4D8C5),
                surfaceContainerHighest: const Color(0xFFDDCFBA),
                primary: const Color(0xFF6F7F5A),
              );
      case ThemePreset.hacker:
        return scheme.copyWith(
          surface: const Color(0xFF000000),
          surfaceContainerLowest: const Color(0xFF000000),
          surfaceContainerLow: const Color(0xFF040A04),
          surfaceContainer: const Color(0xFF071207),
          surfaceContainerHigh: const Color(0xFF0B1A0B),
          surfaceContainerHighest: const Color(0xFF102310),
          onSurface: const Color(0xFF9CFFAE),
          onSurfaceVariant: const Color(0xFF4FCB67),
          primary: const Color(0xFF00E639),
          onPrimary: Colors.black,
          primaryContainer: const Color(0xFF0A3D14),
          onPrimaryContainer: const Color(0xFFB6FFC4),
          outlineVariant: const Color(0xFF14501F),
        );
      case ThemePreset.glass:
        return scheme.copyWith(
          surface: const Color(0xFF0B1120),
          surfaceContainerLowest: const Color(0xFF080D19),
          surfaceContainerLow: const Color(0x331E293B),
          surfaceContainer: const Color(0x4D1E293B),
          surfaceContainerHigh: const Color(0x661E293B),
          surfaceContainerHighest: const Color(0x802B3A55),
          primary: const Color(0xFF7DD3FC),
          outlineVariant: const Color(0x33FFFFFF),
        );
    }
  }

  /// A backdrop drawn behind the whole app (glass look only).
  Gradient? get backdrop => this == ThemePreset.glass
      ? const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0B1120), Color(0xFF1B1F4B), Color(0xFF0F3A4F)],
        )
      : null;
}
