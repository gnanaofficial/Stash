import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Colour tokens. One signature colour (lime), near-black ink, quiet neutrals.
class AppColors {
  // Neutrals
  static const canvas = Color(0xFFF0F1ED);
  static const surface = Color(0xFFFFFFFF);
  static const sunken = Color(0xFFE5E7E0);
  static const hairline = Color(0xFFE3E5DE);
  static const ink = Color(0xFF14170F);
  static const inkMuted = Color(0xFF5B6054);
  static const inkFaint = Color(0xFF8D9286); // icons only, too light for text

  // Signature
  static const lime = Color(0xFFC6F135);

  // Status
  static const positive = Color(0xFF1B7442);
  static const positiveSoft = Color(0xFFD6F0DF);
  static const warning = Color(0xFF8A4F00);
  static const warningSoft = Color(0xFFFFE9C2);
  static const danger = Color(0xFFBF2F1D);
  static const dangerSoft = Color(0xFFFFE0DA);

  // Collection colours, picked by the user through `colorIndex`.
  static const lilac = Color(0xFFD3C9FF);
  static const coral = Color(0xFFFFBFA5);
  static const sky = Color(0xFFB3DAFF);
  static const mint = Color(0xFFA6E6C1);
  static const pink = Color(0xFFFFBFD9);
  static const amber = Color(0xFFFFD970);
  static const tones = [lilac, coral, sky, mint, pink, amber];

  static Color tone(int index) => tones[index % tones.length];

  static Color placeTone(String category) => switch (category.toLowerCase()) {
        'cafe' => amber,
        'food' => coral,
        'shopping' => pink,
        'hotel' => sky,
        _ => mint,
      };

  static Color sourceTone(String source) {
    switch (source.toLowerCase()) {
      case 'instagram':
        return pink;
      case 'youtube':
        return coral;
      case 'github':
        return lilac;
      case 'x':
      case 'twitter':
      case 'reddit':
        return sky;
      case 'pdf':
        return amber;
      default:
        return mint;
    }
  }
}

/// Corner radii.
class AppRadius {
  static const double thumb = 14;
  static const double control = 18;
  static const double card = 24;
  static const double panel = 36;
  static const double pill = 999;
}

/// Layout constants. Vertical rhythm uses multiples of 4.
class AppLayout {
  static const double gutter = 20;
  static const double maxContent = 1040;
  static const double maxReading = 680;

  /// Room a scroll view must leave under its content for the floating nav.
  static const double navClearance = 128;

  /// Horizontal padding that keeps content centred on tablets and desktop.
  static double side(BuildContext context, {double max = maxContent}) {
    final extra = (MediaQuery.sizeOf(context).width - max) / 2;
    return extra > gutter ? extra : gutter;
  }
}

/// Type scale. Six sizes, two working weights.
class AppText {
  static TextStyle _style(
    double size,
    FontWeight weight,
    double tracking,
    double height, [
    Color color = AppColors.ink,
  ]) =>
      GoogleFonts.instrumentSans(
        fontSize: size,
        fontWeight: weight,
        letterSpacing: tracking,
        height: height,
        color: color,
      );

  static final display = _style(42, FontWeight.w600, -1.9, 1.02);
  static final title = _style(30, FontWeight.w600, -1.1, 1.1);
  static final heading = _style(20, FontWeight.w600, -0.5, 1.2);
  static final body = _style(15, FontWeight.w400, -0.1, 1.45);
  static final bodyStrong = _style(15, FontWeight.w600, -0.2, 1.3);
  static final label = _style(13, FontWeight.w500, 0, 1.3, AppColors.inkMuted);
}

class AppTheme {
  static ThemeData light() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.canvas,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      colorScheme: const ColorScheme.light(
        primary: AppColors.ink,
        onPrimary: Colors.white,
        secondary: AppColors.lime,
        onSecondary: AppColors.ink,
        surface: AppColors.surface,
        onSurface: AppColors.ink,
        error: AppColors.danger,
      ),
      textTheme: GoogleFonts.instrumentSansTextTheme().apply(
        bodyColor: AppColors.ink,
        displayColor: AppColors.ink,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.ink,
        contentTextStyle: AppText.bodyStrong.copyWith(color: Colors.white),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
        ),
      ),
      cupertinoOverrideTheme: const CupertinoThemeData(
        brightness: Brightness.light,
        primaryColor: AppColors.ink,
        scaffoldBackgroundColor: AppColors.canvas,
      ),
    );
  }
}
