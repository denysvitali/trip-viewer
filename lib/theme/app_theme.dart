import 'package:flutter/material.dart';

class AppTheme {
  static const _seedColor = Color(0xFF0077B6);

  // Building a ColorScheme from a seed is expensive, so each theme is built
  // lazily and only once.
  static final ThemeData lightTheme = _build(Brightness.light);
  static final ThemeData darkTheme = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _seedColor,
      brightness: brightness,
    );
    final isDark = brightness == Brightness.dark;

    RoundedRectangleBorder rounded(double radius) =>
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: colorScheme.outlineVariant.withAlpha(isDark ? 60 : 100),
          ),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      navigationBarTheme: NavigationBarThemeData(
        elevation: 0,
        indicatorColor: colorScheme.primaryContainer,
        backgroundColor: colorScheme.surface,
      ),
      chipTheme: ChipThemeData(shape: rounded(20)),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 2,
        shape: rounded(16),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest.withAlpha(80),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.primary, width: 2),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      dialogTheme: DialogThemeData(shape: rounded(20)),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: rounded(12),
      ),
    );
  }

  // Block type accent colors. These are tuned for light surfaces: use [accent]
  // when painting them on a themed surface.
  static const flightColor = Color(0xFF1976D2);
  static const hotelColor = Color(0xFF388E3C);
  static const transitColor = Color(0xFFE65100);
  static const placeColor = Color(0xFF7B1FA2);
  static const noteColor = Color(0xFF455A64);

  /// Returns [color] adjusted to stay legible on surfaces of [brightness].
  static Color accent(Color color, Brightness brightness) =>
      brightness == Brightness.dark
          ? Color.lerp(color, Colors.white, 0.5)!
          : color;
}
