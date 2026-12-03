import 'package:flutter/widgets.dart';

import 'glass_tokens.dart';

/// Glass material variants matching Apple Liquid Glass Regular / Clear + Opaque fallback.
enum GlassMaterial {
  /// Default material: strong blur + luminance-adaptive tint for control legibility.
  regular(
    blurScale: 1.0,
    dimAmount: 0.0,
    adaptiveTint: true,
    baseTint: Color(0x24FFFFFF),
    specBoost: 1.0,
  ),

  /// High-transparency material for overlays over live mirror video.
  clear(
    blurScale: 0.35,
    dimAmount: 0.16,
    adaptiveTint: false,
    baseTint: Color(0x14FFFFFF),
    specBoost: 1.2,
  ),

  /// Accessibility / low-power solid fallback.
  opaque(
    blurScale: 0.0,
    dimAmount: 0.0,
    adaptiveTint: false,
    baseTint: GlassTokens.opaqueDark,
    specBoost: 0.0,
  );

  const GlassMaterial({
    required this.blurScale,
    required this.dimAmount,
    required this.adaptiveTint,
    required this.baseTint,
    required this.specBoost,
  });

  final double blurScale;
  final double dimAmount;
  final bool adaptiveTint;
  final Color baseTint;
  final double specBoost;
}

/// Rendering tier selected automatically or overridden in Settings.
enum GlassRenderTier {
  auto,
  lens,
  frosted,
  opaque,
}

/// Corner radii definition for a [LiquidGlass] surface.
@immutable
final class GlassShape {
  const GlassShape.all(double radius)
      : topLeft = radius,
        topRight = radius,
        bottomRight = radius,
        bottomLeft = radius;

  const GlassShape.pill() : this.all(GlassTokens.radiusPill);
  const GlassShape.circle() : this.all(GlassTokens.radiusPill);
  const GlassShape.panel() : this.all(GlassTokens.radiusPanel);
  const GlassShape.rounded(double radius) : this.all(radius);

  const GlassShape.only({
    this.topLeft = 0,
    this.topRight = 0,
    this.bottomRight = 0,
    this.bottomLeft = 0,
  });

  final double topLeft;
  final double topRight;
  final double bottomRight;
  final double bottomLeft;

  BorderRadius toBorderRadius(Size size) {
    final maxR = (size.shortestSide / 2).clamp(0.0, double.infinity);
    return BorderRadius.only(
      topLeft: Radius.circular(topLeft.clamp(0.0, maxR)),
      topRight: Radius.circular(topRight.clamp(0.0, maxR)),
      bottomRight: Radius.circular(bottomRight.clamp(0.0, maxR)),
      bottomLeft: Radius.circular(bottomLeft.clamp(0.0, maxR)),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GlassShape &&
      other.topLeft == topLeft &&
      other.topRight == topRight &&
      other.bottomRight == bottomRight &&
      other.bottomLeft == bottomLeft;

  @override
  int get hashCode => Object.hash(topLeft, topRight, bottomRight, bottomLeft);
}

/// Theme configuration shared across all [LiquidGlass] descendants.
@immutable
final class GlassThemeData {
  const GlassThemeData({
    this.tier = GlassRenderTier.auto,
    this.lightDirection = const Offset(0.866, 0.5),
    this.overLight = false,
    this.accentColor = GlassTokens.signalBlue,
    this.reducedMotion = false,
    this.highContrast = false,
  });

  final GlassRenderTier tier;
  final Offset lightDirection;
  final bool overLight;
  final Color accentColor;
  final bool reducedMotion;
  final bool highContrast;

  Color get inkColor => overLight ? GlassTokens.darkInk : GlassTokens.glassInk;
  Color get mutedInkColor =>
      overLight ? GlassTokens.darkInkMuted : GlassTokens.glassInkMuted;
  Color get hairlineColor =>
      overLight ? GlassTokens.hairlineLight : GlassTokens.hairlineDark;
  Color get opaqueFill =>
      overLight ? GlassTokens.opaqueLight : GlassTokens.opaqueDark;

  GlassThemeData copyWith({
    GlassRenderTier? tier,
    Offset? lightDirection,
    bool? overLight,
    Color? accentColor,
    bool? reducedMotion,
    bool? highContrast,
  }) {
    return GlassThemeData(
      tier: tier ?? this.tier,
      lightDirection: lightDirection ?? this.lightDirection,
      overLight: overLight ?? this.overLight,
      accentColor: accentColor ?? this.accentColor,
      reducedMotion: reducedMotion ?? this.reducedMotion,
      highContrast: highContrast ?? this.highContrast,
    );
  }
}

/// Inherited theme providing [GlassThemeData] and adaptive foreground ink colors.
class GlassTheme extends InheritedWidget {
  const GlassTheme({
    super.key,
    required this.data,
    required super.child,
  });

  final GlassThemeData data;

  static GlassThemeData of(BuildContext context) {
    final widget = context.dependOnInheritedWidgetOfExactType<GlassTheme>();
    final mq = MediaQuery.maybeOf(context);
    final base = widget?.data ?? const GlassThemeData();
    return base.copyWith(
      reducedMotion: base.reducedMotion || (mq?.disableAnimations ?? false),
      highContrast: base.highContrast || (mq?.highContrast ?? false),
    );
  }

  @override
  bool updateShouldNotify(GlassTheme oldWidget) => data != oldWidget.data;
}
