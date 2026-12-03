import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'glass_material.dart';

/// Manages loading `liquid_lens.frag` and building quantized `ImageFilter`
/// pipelines with automatic permanent fallback to Frosted (Tier B) if shader
/// compilation or `ImageFilter.shader` is unsupported on the current engine.
final class GlassLensProgramCache {
  GlassLensProgramCache._();

  static ui.FragmentProgram? _lensProgram;
  static bool _loading = false;
  static bool _shaderBroken = false;
  static final List<VoidCallback> _listeners = <VoidCallback>[];

  static bool get isShaderAvailable =>
      !_shaderBroken && _lensProgram != null && ui.ImageFilter.isShaderFilterSupported;

  static void ensureLoaded(VoidCallback onReady) {
    if (_lensProgram != null || _shaderBroken) return;
    if (!ui.ImageFilter.isShaderFilterSupported) {
      _shaderBroken = true;
      return;
    }
    _listeners.add(onReady);
    if (_loading) return;
    _loading = true;
    ui.FragmentProgram.fromAsset('packages/liquid_glass/shaders/liquid_lens.frag')
        .then((program) {
      _lensProgram = program;
      _loading = false;
      for (final cb in _listeners.toList()) {
        cb();
      }
      _listeners.clear();
    }).catchError((Object _) {
      _shaderBroken = true;
      _loading = false;
      _listeners.clear();
    });
  }

  static void removeListener(VoidCallback cb) => _listeners.remove(cb);

  static ui.FragmentShader? instantiate() {
    if (!isShaderAvailable) return null;
    try {
      return _lensProgram!.fragmentShader();
    } catch (_) {
      _shaderBroken = true;
      return null;
    }
  }
}

/// Resolves the active [GlassRenderTier] for a widget given theme & engine support.
GlassRenderTier resolveGlassTier(GlassThemeData theme, GlassMaterial material) {
  if (material == GlassMaterial.opaque ||
      theme.highContrast ||
      theme.tier == GlassRenderTier.opaque) {
    return GlassRenderTier.opaque;
  }
  if (theme.tier == GlassRenderTier.frosted) {
    return GlassRenderTier.frosted;
  }
  if (GlassLensProgramCache.isShaderAvailable) {
    return GlassRenderTier.lens;
  }
  return GlassRenderTier.frosted;
}

/// Quantized uniform parameters for `liquid_lens.frag`.
@immutable
final class LensShaderParams {
  const LensShaderParams({
    required this.viewSize,
    required this.shape1,
    required this.radii1,
    required this.shape2,
    required this.radius2,
    required this.blendK,
    required this.bevel,
    required this.refractPx,
    required this.falloff,
    required this.dispersion,
    required this.lightDir,
    required this.specStrength,
    required this.rimBandMax,
    required this.tintColor,
    required this.adaptiveTint,
    required this.glassTint,
    required this.dimAmount,
    required this.satFactor,
    required this.press,
    required this.touchPos,
    required this.touchAmp,
    required this.blurRadius,
  });

  final Size viewSize;
  final Rect shape1;
  final BorderRadius radii1;
  final Rect? shape2;
  final double radius2;
  final double blendK;
  final double bevel;
  final double refractPx;
  final double falloff;
  final double dispersion;
  final Offset lightDir;
  final double specStrength;
  final double rimBandMax;
  final Color tintColor;
  final bool adaptiveTint;
  final Color glassTint;
  final double dimAmount;
  final double satFactor;
  final double press;
  final Offset touchPos;
  final double touchAmp;
  final double blurRadius;

  static double q05(double v) => (v * 2).round() / 2.0;
  static double q01(double v) => (v * 100).round() / 100.0;
  static double q005(double v) => (v * 200).round() / 200.0;

  void applyUniforms(ui.FragmentShader sh) {
    var i = 2; // 0..1 reserved for auto-bound u_size.
    sh.setFloat(i++, viewSize.width);
    sh.setFloat(i++, viewSize.height);

    // u_shape1 (cx, cy, hw, hh)
    sh.setFloat(i++, shape1.center.dx);
    sh.setFloat(i++, shape1.center.dy);
    sh.setFloat(i++, shape1.width / 2);
    sh.setFloat(i++, shape1.height / 2);

    // u_radii1 (TL, TR, BR, BL)
    sh.setFloat(i++, radii1.topLeft.x);
    sh.setFloat(i++, radii1.topRight.x);
    sh.setFloat(i++, radii1.bottomRight.x);
    sh.setFloat(i++, radii1.bottomLeft.x);

    // u_shape2 + u_radius2 + u_blendK
    final s2 = shape2;
    if (s2 != null && s2.width > 0 && s2.height > 0) {
      sh.setFloat(i++, s2.center.dx);
      sh.setFloat(i++, s2.center.dy);
      sh.setFloat(i++, s2.width / 2);
      sh.setFloat(i++, s2.height / 2);
    } else {
      sh.setFloat(i++, 0);
      sh.setFloat(i++, 0);
      sh.setFloat(i++, 0);
      sh.setFloat(i++, 0);
    }
    sh.setFloat(i++, radius2);
    sh.setFloat(i++, blendK);

    // Optical geometry
    sh.setFloat(i++, bevel);
    sh.setFloat(i++, refractPx);
    sh.setFloat(i++, falloff);
    sh.setFloat(i++, dispersion);

    // Lighting
    sh.setFloat(i++, q005(lightDir.dx));
    sh.setFloat(i++, q005(lightDir.dy));
    sh.setFloat(i++, specStrength);
    sh.setFloat(i++, rimBandMax);

    // Tints & vibrancy
    sh.setFloat(i++, tintColor.r);
    sh.setFloat(i++, tintColor.g);
    sh.setFloat(i++, tintColor.b);
    sh.setFloat(i++, tintColor.a);
    sh.setFloat(i++, adaptiveTint ? 1.0 : 0.0);

    sh.setFloat(i++, glassTint.r);
    sh.setFloat(i++, glassTint.g);
    sh.setFloat(i++, glassTint.b);
    sh.setFloat(i++, glassTint.a);
    sh.setFloat(i++, dimAmount);
    sh.setFloat(i++, satFactor);

    // Press liquid
    sh.setFloat(i++, q01(press));
    sh.setFloat(i++, touchPos.dx);
    sh.setFloat(i++, touchPos.dy);
    sh.setFloat(i++, q01(touchAmp));
  }

  @override
  bool operator ==(Object other) =>
      other is LensShaderParams &&
      other.viewSize == viewSize &&
      other.shape1 == shape1 &&
      other.radii1 == radii1 &&
      other.shape2 == shape2 &&
      other.radius2 == radius2 &&
      other.blendK == blendK &&
      other.bevel == bevel &&
      other.refractPx == refractPx &&
      other.falloff == falloff &&
      other.dispersion == dispersion &&
      q005(other.lightDir.dx) == q005(lightDir.dx) &&
      q005(other.lightDir.dy) == q005(lightDir.dy) &&
      other.specStrength == specStrength &&
      other.rimBandMax == rimBandMax &&
      other.tintColor == tintColor &&
      other.adaptiveTint == adaptiveTint &&
      other.glassTint == glassTint &&
      other.dimAmount == dimAmount &&
      other.satFactor == satFactor &&
      q01(other.press) == q01(press) &&
      other.touchPos == touchPos &&
      q01(other.touchAmp) == q01(touchAmp) &&
      q05(other.blurRadius) == q05(blurRadius);

  @override
  int get hashCode => Object.hashAll([
        viewSize,
        shape1,
        radii1,
        shape2,
        radius2,
        blendK,
        bevel,
        refractPx,
        falloff,
        dispersion,
        q005(lightDir.dx),
        q005(lightDir.dy),
        specStrength,
        rimBandMax,
        tintColor,
        adaptiveTint,
        glassTint,
        dimAmount,
        satFactor,
        q01(press),
        touchPos,
        q01(touchAmp),
        q05(blurRadius),
      ]);
}

/// CustomPainter for Tier B Frosted fallback: draws dual symmetric specular rim
/// lobes (`pow(dot(N, -L), 4.5)`) at 30° / 210° and subtle inner facing glow.
class FrostedRimPainter extends CustomPainter {
  const FrostedRimPainter({
    required this.borderRadius,
    required this.lightDirection,
    required this.specStrength,
    required this.press,
    required this.overLight,
  });

  final BorderRadius borderRadius;
  final Offset lightDirection;
  final double specStrength;
  final double press;
  final bool overLight;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect);

    final angle = math.atan2(-lightDirection.dy, -lightDirection.dx);
    final intensity = (0.68 * specStrength * (1.0 - 0.35 * press)).clamp(0.0, 1.0);
    final rimColor = overLight
        ? Color.fromRGBO(255, 255, 255, intensity * 0.85)
        : Color.fromRGBO(255, 255, 255, intensity * 0.72);
    final faintColor = Color.fromRGBO(255, 255, 255, intensity * 0.08);

    // Two opposing specular lobes aligned to light axis and 180° opposite.
    final sweep = SweepGradient(
      center: Alignment.center,
      transform: GradientRotation(angle),
      colors: [
        rimColor,
        faintColor,
        faintColor,
        rimColor,
        faintColor,
        faintColor,
        rimColor,
      ],
      stops: const [0.0, 0.16, 0.34, 0.50, 0.66, 0.84, 1.0],
    );

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..shader = sweep.createShader(rect);

    canvas.drawRRect(rrect.deflate(0.75), strokePaint);

    // Subtle inner facing highlight on the light-facing edge.
    final innerGlow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..shader = LinearGradient(
        begin: Alignment(-lightDirection.dx, -lightDirection.dy),
        end: Alignment(lightDirection.dx, lightDirection.dy),
        colors: [
          Color.fromRGBO(255, 255, 255, intensity * 0.16),
          const Color(0x00FFFFFF),
        ],
        stops: const [0.0, 0.45],
      ).createShader(rect);
    canvas.drawRRect(rrect.deflate(2.0), innerGlow);
  }

  @override
  bool shouldRepaint(FrostedRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.lightDirection != lightDirection ||
      oldDelegate.specStrength != specStrength ||
      oldDelegate.press != press ||
      oldDelegate.overLight != overLight;
}

/// Builds a 4x5 saturation color matrix for Tier B Frosted fallback.
ColorFilter saturationColorFilter(double saturation) {
  final s = saturation;
  final invSat = 1.0 - s;
  const rWeight = 0.2126;
  const gWeight = 0.7152;
  const bWeight = 0.0722;

  final r = rWeight * invSat;
  final g = gWeight * invSat;
  final b = bWeight * invSat;

  return ColorFilter.matrix(<double>[
    r + s, g, b, 0, 0,
    r, g + s, b, 0, 0,
    r, g, b + s, 0, 0,
    0, 0, 0, 1, 0,
  ]);
}
