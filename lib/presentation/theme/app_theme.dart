import 'package:material_ui/material_ui.dart';

/// Calm editorial themes for sustained reading: warm paper light and soft charcoal dark.
class AppTheme {
  const AppTheme._();

  static const Color _lightBg = Color(0xFFFAF7F2);
  static const Color _lightSurface = Color(0xFFFFFDF9);
  static const Color _lightSurfaceAlt = Color(0xFFF1EBE0);
  static const Color _lightInk = Color(0xFF1E1D1B);
  static const Color _lightMuted = Color(0xFF666057);
  static const Color _lightPrimary = Color(0xFF2B5450);
  static const Color _lightSecondary = Color(0xFF9E5A36);
  static const Color _lightOutline = Color(0xFFE2D9CA);

  static const Color _darkBg = Color(0xFF181A1F);
  static const Color _darkSurface = Color(0xFF20232A);
  static const Color _darkSurfaceAlt = Color(0xFF282C35);
  static const Color _darkInk = Color(0xFFE9E6DF);
  static const Color _darkMuted = Color(0xFFA4A099);
  static const Color _darkPrimary = Color(0xFF7CB6AF);
  static const Color _darkSecondary = Color(0xFFD9956C);
  static const Color _darkOutline = Color(0xFF353A45);

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: _lightPrimary,
      onPrimary: Colors.white,
      secondary: _lightSecondary,
      onSecondary: Colors.white,
      surface: _lightSurface,
      onSurface: _lightInk,
      surfaceContainerHighest: _lightSurfaceAlt,
      outline: _lightOutline,
      outlineVariant: _lightOutline,
    );

    return _buildTheme(
      scheme: scheme,
      scaffoldBg: _lightBg,
      mutedText: _lightMuted,
    );
  }

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: _darkPrimary,
      onPrimary: Color(0xFF102422),
      secondary: _darkSecondary,
      onSecondary: Color(0xFF27170D),
      surface: _darkSurface,
      onSurface: _darkInk,
      surfaceContainerHighest: _darkSurfaceAlt,
      outline: _darkOutline,
      outlineVariant: _darkOutline,
    );

    return _buildTheme(
      scheme: scheme,
      scaffoldBg: _darkBg,
      mutedText: _darkMuted,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme scheme,
    required Color scaffoldBg,
    required Color mutedText,
  }) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
    );

    return base.copyWith(
      textTheme: base.textTheme.copyWith(
        headlineSmall: base.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: scheme.onSurface,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(
          fontSize: 16.5,
          height: 1.65,
          color: scheme.onSurface,
        ),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(
          height: 1.45,
          color: scheme.onSurface,
        ),
        bodySmall: base.textTheme.bodySmall?.copyWith(
          color: mutedText,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primary.withValues(alpha: 0.14),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primary.withValues(alpha: 0.16),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
      ),
    );
  }
}
