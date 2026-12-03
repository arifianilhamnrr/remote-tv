import 'package:flutter/widgets.dart';

/// Semantic color, spacing, radius, and motion tokens from `docs/DESIGN.md`.
abstract final class GlassTokens {
  // Dark palette (default)
  static const Color livingRoomNight = Color(0xFF0B0B0E);
  static const Color deepZinc = Color(0xFF16161A);
  static const Color opaqueDark = Color(0xFF2A2A2E);
  static const Color glassInk = Color(0xFFFFFFFF);
  static const Color glassInkMuted = Color(0xB8FFFFFF);
  static const Color hairlineDark = Color(0x40FFFFFF);
  static const Color innerFillDark = Color(0x14FFFFFF);

  // Light palette
  static const Color paperMist = Color(0xFFEEF0F4);
  static const Color opaqueLight = Color(0xFFF2F2F6);
  static const Color darkInk = Color(0xDE000000);
  static const Color darkInkMuted = Color(0x8C000000);
  static const Color hairlineLight = Color(0x33000000);
  static const Color innerFillLight = Color(0x12000000);

  // Single accent
  static const Color signalBlue = Color(0xFF4A8FE7);
  static const Color signalBlueGlassTint = Color(0x4C4A8FE7);
  static const Color signalBlueChipTint = Color(0x664A8FE7);

  // Status indicators (dots & small icons only)
  static const Color linkGreen = Color(0xFF3FB37F);
  static const Color amberWait = Color(0xFFE0A43A);
  static const Color signalLost = Color(0xFFE5534B);

  // Scrims & contact shadow
  static const Color dialogScrim = Color(0x52000000); // 32%
  static const Color contactShadow = Color(0x2E000000); // 18%

  // Radii
  static const double radiusPill = 999;
  static const double radiusPanel = 28;
  static const double radiusInner = 16;
  static const double radiusMirror = 20;

  // 4pt spacing scale
  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space20 = 20;
  static const double space24 = 24;
  static const double space32 = 32;
  static const double space40 = 40;
  static const double space56 = 56;

  // Motion durations
  static const Duration pressInDuration = Duration(milliseconds: 180);
  static const Duration pressOutDuration = Duration(milliseconds: 320);
  static const Duration dropletDuration = Duration(milliseconds: 380);
  static const Duration toastInDuration = Duration(milliseconds: 260);
  static const Duration toastOutDuration = Duration(milliseconds: 180);
  static const Duration dialogInDuration = Duration(milliseconds: 250);
  static const Duration dialogOutDuration = Duration(milliseconds: 150);
  static const Duration chipCheckDuration = Duration(milliseconds: 160);
  static const Duration overlayFadeDuration = Duration(milliseconds: 200);
  static const Duration ambientCrossfadeDuration = Duration(milliseconds: 600);
  static const Duration reducedMotionFade = Duration(milliseconds: 100);

  // Spring physics
  static const SpringDescription defaultSpring = SpringDescription(
    mass: 1,
    stiffness: 400,
    damping: 30,
  );
  static const SpringDescription dropletSpring = SpringDescription(
    mass: 1,
    stiffness: 260,
    damping: 22,
  );
}
