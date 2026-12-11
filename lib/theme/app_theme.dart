import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Quantix-inspired Design System — Auto Dark & Light Theme Tokens
/// Aesthetic: Deep Obsidian Midnight / Crisp Pearl Alabaster, Cool Slate-Indigo
/// Ambient Glow, Luminous Hairline Borders, and High-Contrast Tabular Typography.
class AppColors {
  // Brand Indigo-Periwinkle Accent
  static const Color primaryLight = Color(0xFF5459E8);
  static const Color primaryDark = Color(0xFF7B81FF);
  static const Color primaryGlow = Color(0xFF6366F1);
  static const Color secondaryAccentLight = Color(0xFF7C3AED);
  static const Color secondaryAccentDark = Color(0xFF9D9BFF);

  // Canvas / Scaffold Background
  static const Color canvasLight = Color(0xFFF5F6FA);
  static const Color canvasDark = Color(0xFF090A0F);

  // Atmospheric Top Glow Wash (top-left slate-indigo radiance)
  static const Color ambientTopLight = Color(0xFFE5E8F8);
  static const Color ambientTopDark = Color(0xFF1D2136);

  // Card / Surface Background
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color surfaceDark = Color(0xFF11131A);

  // Elevated / Active Frosted Pill Surface
  static const Color surfaceElevatedLight = Color(0xFFF8F9FE);
  static const Color surfaceElevatedDark = Color(0xFF191C26);

  // Secondary Nested Surface / Inputs
  static const Color surfaceNestedLight = Color(0xFFEEF0F7);
  static const Color surfaceNestedDark = Color(0xFF161822);

  // Borders & Hairline Dividers
  static const Color borderLight = Color(0xFFE2E5F1);
  static const Color borderDark = Color(0xFF222534);
  static const Color borderSubtleDark = Color(0xFF191B26);
  static const Color borderHighlightLight = Color(0xFFC7CDE8);
  static const Color borderHighlightDark = Color(0xFF343952);

  // Typography (WCAG AA >= 4.5:1 verified against respective surfaces)
  static const Color textPrimaryLight = Color(0xFF0F121E);
  static const Color textPrimaryDark = Color(0xFFF5F6FA);
  static const Color textSecondaryLight = Color(0xFF545B73);
  static const Color textSecondaryDark = Color(0xFF9398AE);
  static const Color textTertiaryLight = Color(0xFF676F87);
  static const Color textTertiaryDark = Color(0xFF81879E);

  // Semantic Status Accents
  static const Color success = Color(0xFF10B981);
  static const Color successLight = Color(0xFF059669);
  static const Color successDark = Color(0xFF34D399);

  static const Color warning = Color(0xFFF59E0B);
  static const Color warningLight = Color(0xFFB45309);
  static const Color warningDark = Color(0xFFFBBF24);

  static const Color error = Color(0xFFEF4444);
  static const Color errorLight = Color(0xFFDC2626);
  static const Color errorDark = Color(0xFFF87171);

  static const Color info = Color(0xFF3B82F6);
  static const Color infoLight = Color(0xFF2563EB);
  static const Color infoDark = Color(0xFF60A5FA);

  // Dynamic Theme Accessors
  static Color primary(bool isDark) => isDark ? primaryDark : primaryLight;
  static Color secondaryAccent(bool isDark) =>
      isDark ? secondaryAccentDark : secondaryAccentLight;
  static Color canvas(bool isDark) => isDark ? canvasDark : canvasLight;
  static Color background(bool isDark) => canvas(isDark);
  static Color ambientTop(bool isDark) =>
      isDark ? ambientTopDark : ambientTopLight;
  static Color surface(bool isDark) => isDark ? surfaceDark : surfaceLight;
  static Color surfaceElevated(bool isDark) =>
      isDark ? surfaceElevatedDark : surfaceElevatedLight;
  static Color surfaceNested(bool isDark) =>
      isDark ? surfaceNestedDark : surfaceNestedLight;
  static Color border(bool isDark) => isDark ? borderDark : borderLight;
  static Color borderHighlight(bool isDark) =>
      isDark ? borderHighlightDark : borderHighlightLight;
  static Color textPrimary(bool isDark) =>
      isDark ? textPrimaryDark : textPrimaryLight;
  static Color textSecondary(bool isDark) =>
      isDark ? textSecondaryDark : textSecondaryLight;
  static Color textTertiary(bool isDark) =>
      isDark ? textTertiaryDark : textTertiaryLight;

  static Color successTone(bool isDark) => isDark ? successDark : successLight;
  static Color warningTone(bool isDark) => isDark ? warningDark : warningLight;
  static Color errorTone(bool isDark) => isDark ? errorDark : errorLight;
  static Color infoTone(bool isDark) => isDark ? infoDark : infoLight;

  static Color successSoft(bool isDark) =>
      isDark ? const Color(0xFF102820) : const Color(0xFFECFDF5);
  static Color warningSoft(bool isDark) =>
      isDark ? const Color(0xFF281F0F) : const Color(0xFFFFFBEB);
  static Color errorSoft(bool isDark) =>
      isDark ? const Color(0xFF2A1418) : const Color(0xFFFEF2F2);
  static Color infoSoft(bool isDark) =>
      isDark ? const Color(0xFF132038) : const Color(0xFFEFF6FF);
  static Color primarySoft(bool isDark) =>
      isDark ? const Color(0xFF1E223A) : const Color(0xFFECEEFF);

  static List<BoxShadow> cardShadow(bool isDark) {
    if (isDark) {
      return [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.48),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
        BoxShadow(
          color: primaryDark.withValues(alpha: 0.05),
          blurRadius: 12,
          offset: const Offset(0, 2),
        ),
      ];
    } else {
      return [
        BoxShadow(
          color: const Color(0xFF0F121E).withValues(alpha: 0.05),
          blurRadius: 20,
          offset: const Offset(0, 6),
        ),
        BoxShadow(
          color: primaryLight.withValues(alpha: 0.03),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ];
    }
  }

  static LinearGradient primaryGradient(bool isDark) {
    if (isDark) {
      return const LinearGradient(
        colors: [Color(0xFF8B90FF), Color(0xFF6B6FF5), Color(0xFF5658DC)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
    } else {
      return const LinearGradient(
        colors: [Color(0xFF5459E8), Color(0xFF7B61FF)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
    }
  }

  static LinearGradient activeNavGradient(bool isDark) {
    if (isDark) {
      return const LinearGradient(
        colors: [Color(0xFF232638), Color(0xFF171924)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
    } else {
      return const LinearGradient(
        colors: [Color(0xFFFFFFFF), Color(0xFFF0F2FF)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
    }
  }
}

/// Shared Typography Tokens matching the Quantix aesthetic:
/// - Plus Jakarta Sans for Display, Headings, and Tabular Hero Metrics
/// - Inter for crisp body copy, labels, and compact controls
/// - JetBrains Mono for Batch IDs, technical logs, and JSON payloads
class AppTypography {
  static TextStyle display(
    bool isDark, {
    double size = 24,
    FontWeight weight = FontWeight.w700,
    Color? color,
    double letterSpacing = -0.6,
    double height = 1.18,
  }) {
    return GoogleFonts.plusJakartaSans(
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      height: height,
      color: color ?? AppColors.textPrimary(isDark),
    );
  }

  static TextStyle heading(
    bool isDark, {
    double size = 18,
    FontWeight weight = FontWeight.w700,
    Color? color,
    double letterSpacing = -0.35,
  }) {
    return GoogleFonts.plusJakartaSans(
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      color: color ?? AppColors.textPrimary(isDark),
    );
  }

  static TextStyle numeric(
    bool isDark, {
    double size = 20,
    FontWeight weight = FontWeight.w700,
    Color? color,
    double letterSpacing = -0.4,
  }) {
    return GoogleFonts.plusJakartaSans(
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      color: color ?? AppColors.textPrimary(isDark),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static TextStyle body(
    bool isDark, {
    double size = 13.5,
    FontWeight weight = FontWeight.w500,
    Color? color,
    double? height,
  }) {
    return GoogleFonts.inter(
      fontSize: size,
      fontWeight: weight,
      height: height,
      color: color ?? AppColors.textPrimary(isDark),
    );
  }

  static TextStyle label(
    bool isDark, {
    double size = 11.5,
    FontWeight weight = FontWeight.w600,
    Color? color,
    double letterSpacing = 0.1,
  }) {
    return GoogleFonts.inter(
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      color: color ?? AppColors.textSecondary(isDark),
    );
  }

  static TextStyle mono(
    bool isDark, {
    double size = 12,
    FontWeight weight = FontWeight.w600,
    Color? color,
  }) {
    return GoogleFonts.jetBrainsMono(
      fontSize: size,
      fontWeight: weight,
      color: color ?? AppColors.textPrimary(isDark),
    );
  }
}

class AppTheme {
  static ThemeData lightTheme() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: GoogleFonts.inter().fontFamily,
      fontFamilyFallback: const ['Roboto', 'sans-serif', 'Arial'],
      textTheme: TextTheme(
        displaySmall: AppTypography.display(false, size: 28),
        headlineMedium: AppTypography.display(false, size: 22),
        titleLarge: AppTypography.heading(false, size: 18),
        titleMedium: AppTypography.heading(false, size: 15),
        bodyLarge: AppTypography.body(false, size: 15),
        bodyMedium: AppTypography.body(false, size: 13.5),
        labelLarge: AppTypography.label(false, size: 13),
      ),
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.primaryLight,
        brightness: Brightness.light,
        primary: AppColors.primaryLight,
        secondary: AppColors.secondaryAccentLight,
        surface: AppColors.surfaceLight,
        onSurface: AppColors.textPrimaryLight,
        error: AppColors.errorLight,
      ),
      scaffoldBackgroundColor: AppColors.canvasLight,
      cardColor: AppColors.surfaceLight,
      dividerColor: AppColors.borderLight,
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surfaceLight,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.borderLight),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.surfaceLight,
        foregroundColor: AppColors.textPrimaryLight,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: AppTypography.heading(false, size: 16),
      ),
    );
  }

  static ThemeData darkTheme() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: GoogleFonts.inter().fontFamily,
      fontFamilyFallback: const ['Roboto', 'sans-serif', 'Arial'],
      textTheme: TextTheme(
        displaySmall: AppTypography.display(true, size: 28),
        headlineMedium: AppTypography.display(true, size: 22),
        titleLarge: AppTypography.heading(true, size: 18),
        titleMedium: AppTypography.heading(true, size: 15),
        bodyLarge: AppTypography.body(true, size: 15),
        bodyMedium: AppTypography.body(true, size: 13.5),
        labelLarge: AppTypography.label(true, size: 13),
      ),
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.primaryDark,
        brightness: Brightness.dark,
        primary: AppColors.primaryDark,
        secondary: AppColors.secondaryAccentDark,
        surface: AppColors.surfaceDark,
        onSurface: AppColors.textPrimaryDark,
        error: AppColors.errorDark,
      ),
      scaffoldBackgroundColor: AppColors.canvasDark,
      cardColor: AppColors.surfaceDark,
      dividerColor: AppColors.borderDark,
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surfaceDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.borderDark),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.surfaceDark,
        foregroundColor: AppColors.textPrimaryDark,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: AppTypography.heading(true, size: 16),
      ),
    );
  }
}
