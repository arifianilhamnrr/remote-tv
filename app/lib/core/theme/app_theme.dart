import 'package:flutter/material.dart';
import 'package:liquid_glass/liquid_glass.dart';

/// Application theme configuring Geist / Geist Mono typography and Zinc bases.
abstract final class AppTheme {
  static const String fontSans = 'Geist';
  static const String fontMono = 'GeistMono';

  static ThemeData dark() => _build(Brightness.dark);
  static ThemeData light() => _build(Brightness.light);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final bg = isDark ? GlassTokens.livingRoomNight : GlassTokens.paperMist;
    final surface = isDark ? GlassTokens.deepZinc : GlassTokens.opaqueLight;
    final onSurface = isDark ? GlassTokens.glassInk : GlassTokens.darkInk;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontSans,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: GlassTokens.signalBlue,
        onPrimary: Colors.white,
        secondary: GlassTokens.signalBlue,
        onSecondary: Colors.white,
        error: GlassTokens.signalLost,
        onError: Colors.white,
        surface: surface,
        onSurface: onSurface,
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          fontFamily: fontSans,
          fontSize: 28,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.5,
          color: onSurface,
        ),
        titleLarge: TextStyle(
          fontFamily: fontSans,
          fontSize: 20,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: onSurface,
        ),
        bodyMedium: TextStyle(
          fontFamily: fontSans,
          fontSize: 15,
          height: 1.45,
          color: onSurface,
        ),
        labelLarge: TextStyle(
          fontFamily: fontSans,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: onSurface,
        ),
      ),
    );
  }

  static TextStyle mono({
    double size = 13,
    FontWeight weight = FontWeight.w500,
    Color? color,
    double letterSpacing = 0,
  }) {
    return TextStyle(
      fontFamily: fontMono,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      color: color,
    );
  }
}
