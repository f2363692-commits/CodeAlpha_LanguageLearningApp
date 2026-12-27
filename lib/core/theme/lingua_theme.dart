import 'package:flutter/material.dart';

/// Unified LinguaFlow Design System inspired by the `claude` & `notion`
/// editorial specs in `awesome-design-md`:
/// - Warm parchment cream canvas in light mode (`#FAF9F5`)
/// - Warm obsidian canvas in dark mode (`#181715`)
/// - Signature terracotta coral primary (`#CC785C`)
/// - Calm editorial teal for translations & mastery (`#2A9D8F` / `#5DB8A6`)
/// - Soft hairline borders (`#E6DFD8` light / `#35322C` dark) with zero heavy shadows
class LinguaTheme {
  const LinguaTheme._();

  // Brand & Semantic Tokens
  static const Color brandPrimary = Color(0xFFCC785C); // Terracotta coral
  static const Color brandPrimaryDark = Color(0xFFD98A6C); // Dark mode lift
  static const Color brandPrimaryActive = Color(0xFFA9583E);
  static const Color brandAccent = Color(0xFF2A9D8F); // Calm editorial teal
  static const Color brandAccentDark = Color(0xFF5DB8A6);
  static const Color brandAmber = Color(0xFFD99026);
  static const Color brandDanger = Color(0xFFC64545);
  static const Color brandPlum = Color(0xFF6B5B95); // Phrasal verbs / B2-C1

  // Light Editorial Neutrals
  static const Color lightCanvas = Color(0xFFFAF9F5);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceSoft = Color(0xFFF3EFE8);
  static const Color lightHairline = Color(0xFFE6DFD8);
  static const Color lightInk = Color(0xFF141413);
  static const Color lightBody = Color(0xFF3D3D3A);
  static const Color lightMuted = Color(0xFF6C6A64);

  // Dark Obsidian Editorial Neutrals
  static const Color darkCanvas = Color(0xFF181715);
  static const Color darkSurface = Color(0xFF201E1B);
  static const Color darkSurfaceElevated = Color(0xFF282521);
  static const Color darkHairline = Color(0xFF38342E);
  static const Color darkInk = Color(0xFFFAF9F5);
  static const Color darkMuted = Color(0xFFA09D96);

  static Color cefrColor(String cefr) {
    return switch (cefr) {
      'A1' => const Color(0xFF2A9D8F),
      'A2' => const Color(0xFF3D8C6F),
      'B1' => const Color(0xFF4A6FA5),
      'B2' => const Color(0xFF6B5B95),
      'C1' => const Color(0xFF9C516A),
      'Top 3000' => brandAmber,
      _ => const Color(0xFF6C6A64),
    };
  }

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: brandPrimary,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFF7E5DC),
      onPrimaryContainer: Color(0xFF5D2A1A),
      secondary: brandAccent,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFDCEFEB),
      onSecondaryContainer: Color(0xFF154E47),
      tertiary: brandPlum,
      onTertiary: Colors.white,
      error: brandDanger,
      onError: Colors.white,
      surface: lightCanvas,
      onSurface: lightInk,
      onSurfaceVariant: lightMuted,
      outline: Color(0xFFCFC8C0),
      outlineVariant: lightHairline,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: lightCanvas,
      appBarTheme: const AppBarTheme(
        backgroundColor: lightCanvas,
        surfaceTintColor: Colors.transparent,
        foregroundColor: lightInk,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: lightInk,
          fontSize: 19,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: lightSurface,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: lightHairline, width: 1),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: lightSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: const Color(0xFFF5E3DB),
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final sel = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
            color: sel ? brandPrimaryActive : lightMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final sel = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 23,
            color: sel ? brandPrimaryActive : lightMuted,
          );
        }),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: lightSurfaceSoft,
        selectedColor: const Color(0xFFF5E3DB),
        side: const BorderSide(color: lightHairline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: const TextStyle(
          color: lightBody,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          foregroundColor: lightInk,
          side: const BorderSide(color: lightHairline),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: lightSurfaceSoft,
        hintStyle: const TextStyle(color: lightMuted, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: lightHairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: lightHairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: brandPrimary, width: 1.4),
        ),
      ),
      dividerTheme: const DividerThemeData(color: lightHairline, thickness: 1),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: lightSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: lightInk,
        contentTextStyle: const TextStyle(color: lightCanvas),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: brandPrimaryDark,
      onPrimary: Color(0xFF1F1612),
      primaryContainer: Color(0xFF3E2A22),
      onPrimaryContainer: Color(0xFFF7D6C8),
      secondary: brandAccentDark,
      onSecondary: Color(0xFF0E2320),
      secondaryContainer: Color(0xFF1C3531),
      onSecondaryContainer: Color(0xFFBFE8DF),
      tertiary: Color(0xFF9F8FD1),
      onTertiary: Color(0xFF1B1629),
      error: Color(0xFFE06C6C),
      onError: Color(0xFF281111),
      surface: darkCanvas,
      onSurface: darkInk,
      onSurfaceVariant: darkMuted,
      outline: Color(0xFF4B463F),
      outlineVariant: darkHairline,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: darkCanvas,
      appBarTheme: const AppBarTheme(
        backgroundColor: darkCanvas,
        surfaceTintColor: Colors.transparent,
        foregroundColor: darkInk,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: darkInk,
          fontSize: 19,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: darkSurface,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: darkHairline, width: 1),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: darkSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: const Color(0xFF3B2922),
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final sel = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
            color: sel ? brandPrimaryDark : darkMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final sel = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 23,
            color: sel ? brandPrimaryDark : darkMuted,
          );
        }),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: darkSurfaceElevated,
        selectedColor: const Color(0xFF3E2A22),
        side: const BorderSide(color: darkHairline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: const TextStyle(
          color: darkInk,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          foregroundColor: darkInk,
          side: const BorderSide(color: darkHairline),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: darkSurfaceElevated,
        hintStyle: const TextStyle(color: darkMuted, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: darkHairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: darkHairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: brandPrimaryDark, width: 1.4),
        ),
      ),
      dividerTheme: const DividerThemeData(color: darkHairline, thickness: 1),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: darkSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: darkSurfaceElevated,
        contentTextStyle: const TextStyle(color: darkInk),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
