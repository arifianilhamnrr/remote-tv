import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'glass_material.dart';
import 'glass_tokens.dart';
import 'lens_renderer.dart';

/// Core Liquid Glass container supporting Tier A (GLSL refraction lens),
/// Tier B (frosted blur + saturation + dual-lobe rim), and Tier C (opaque).
class LiquidGlass extends StatefulWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.material = GlassMaterial.regular,
    this.shape = const GlassShape.pill(),
    this.bevelWidth = 48,
    this.refractionHeight = 160,
    this.refractionFalloff = 2,
    this.dispersion = 0.10,
    this.blurAmount = 0.0625,
    this.saturation = 1.4,
    this.adaptiveTint,
    this.glassTint = const Color(0x00000000),
    this.press = 0.0,
    this.touchPos,
    this.touchAmp = 0.0,
    this.pressScale = 1.0,
    this.secondaryShape,
    this.secondaryRadius = 0,
    this.blendK = 0,
    this.adaptiveLensScale = true,
    this.contactShadow = false,
    this.onAppearanceChanged,
    this.padding,
  });

  final Widget child;
  final GlassMaterial material;
  final GlassShape shape;
  final double bevelWidth;
  final double refractionHeight;
  final double refractionFalloff;
  final double dispersion;
  final double blurAmount;
  final double saturation;
  final bool? adaptiveTint;
  final Color glassTint;
  final double press;
  final Offset? touchPos;
  final double touchAmp;
  final double pressScale;
  final Rect? secondaryShape;
  final double secondaryRadius;
  final double blendK;
  final bool adaptiveLensScale;
  final bool contactShadow;
  final ValueChanged<bool>? onAppearanceChanged;
  final EdgeInsetsGeometry? padding;

  @override
  State<LiquidGlass> createState() => _LiquidGlassState();
}

class _LiquidGlassState extends State<LiquidGlass> {
  ui.FragmentShader? _shader;
  LensShaderParams? _lastParams;
  ui.ImageFilter? _cachedFilter;
  bool _shaderRuntimeFailed = false;

  void _onShaderLoaded() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    GlassLensProgramCache.ensureLoaded(_onShaderLoaded);
  }

  @override
  void dispose() {
    GlassLensProgramCache.removeListener(_onShaderLoaded);
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    var tier = resolveGlassTier(theme, widget.material);
    if (_shaderRuntimeFailed && tier == GlassRenderTier.lens) {
      tier = GlassRenderTier.frosted;
    }

    final Widget content = widget.padding != null
        ? Padding(padding: widget.padding!, child: widget.child)
        : widget.child;

    final styledChild = IconTheme.merge(
      data: IconThemeData(color: theme.inkColor, size: 24),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: theme.inkColor),
        child: content,
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
        final h = constraints.hasBoundedHeight ? constraints.maxHeight : 0.0;

        Widget body;
        if (tier == GlassRenderTier.opaque) {
          body = _buildOpaque(theme, styledChild);
        } else if (tier == GlassRenderTier.lens && w > 0 && h > 0) {
          body = _buildLens(theme, Size(w, h), styledChild);
        } else {
          body = _buildFrosted(theme, styledChild);
        }

        if (widget.pressScale != 1.0 && !theme.reducedMotion) {
          body = Transform.scale(
            scale: widget.pressScale,
            child: body,
          );
        }
        return body;
      },
    );
  }

  Widget _buildOpaque(GlassThemeData theme, Widget child) {
    return Container(
      decoration: ShapeDecoration(
        color: widget.glassTint.a > 0.02
            ? Color.alphaBlend(widget.glassTint, theme.opaqueFill)
            : theme.opaqueFill,
        shape: RoundedRectangleBorder(
          borderRadius: widget.shape.toBorderRadius(const Size.square(200)),
          side: BorderSide(color: theme.hairlineColor, width: 1),
        ),
      ),
      child: child,
    );
  }

  Widget _buildFrosted(GlassThemeData theme, Widget child) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(
          box.maxWidth.isFinite ? box.maxWidth : 200,
          box.maxHeight.isFinite ? box.maxHeight : 64,
        );
        final radii = widget.shape.toBorderRadius(size);
        final blurPx =
            ((theme.overLight ? 12.0 : 4.0) + widget.blurAmount * 32.0) *
                widget.material.blurScale;
        final sigma = LensShaderParams.q05(blurPx * 0.5);

        final tint = theme.overLight
            ? const Color(0x33000000)
            : widget.material.baseTint;
        final effectiveTint = widget.glassTint.a > 0.002
            ? Color.alphaBlend(widget.glassTint, tint)
            : tint;
        final dimOverlay = widget.material.dimAmount > 0
            ? Color.fromRGBO(0, 0, 0, widget.material.dimAmount)
            : const Color(0x00000000);

        final blurFilter = ui.ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.clamp,
        );
        final filter = widget.saturation != 1.0
            ? ui.ImageFilter.compose(
                outer: saturationColorFilter(widget.saturation),
                inner: blurFilter,
              )
            : blurFilter;

        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radii,
            boxShadow: widget.contactShadow
                ? const [
                    BoxShadow(
                      color: GlassTokens.contactShadow,
                      blurRadius: 24,
                      offset: Offset(0, 8),
                    ),
                  ]
                : null,
          ),
          child: ClipRRect(
            borderRadius: radii,
            child: BackdropFilter.grouped(
              filter: filter,
              child: CustomPaint(
                foregroundPainter: FrostedRimPainter(
                  borderRadius: radii,
                  lightDirection: theme.lightDirection,
                  specStrength: widget.material.specBoost,
                  press: widget.press,
                  overLight: theme.overLight,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(dimOverlay, effectiveTint),
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLens(GlassThemeData theme, Size size, Widget child) {
    final radii = widget.shape.toBorderRadius(size);
    final minSide = math.max(size.shortestSide, 1.0);
    final effBevel = widget.adaptiveLensScale
        ? widget.bevelWidth.clamp(2.0, minSide * 0.3)
        : widget.bevelWidth;
    final effRefract = widget.adaptiveLensScale
        ? widget.refractionHeight.clamp(0.0, minSide * 0.7)
        : widget.refractionHeight;
    final effRimMax = widget.adaptiveLensScale
        ? math.min(6.0, minSide * 0.05).clamp(2.0, 6.0)
        : 6.0;

    final blurPx =
        ((theme.overLight ? 12.0 : 4.0) + widget.blurAmount * 32.0) *
            widget.material.blurScale;

    final params = LensShaderParams(
      viewSize: size,
      shape1: Offset.zero & size,
      radii1: radii,
      shape2: widget.secondaryShape,
      radius2: widget.secondaryRadius,
      blendK: widget.blendK,
      bevel: effBevel,
      refractPx: effRefract,
      falloff: widget.refractionFalloff,
      dispersion: widget.dispersion,
      lightDir: theme.lightDirection,
      specStrength: widget.material.specBoost,
      rimBandMax: effRimMax,
      tintColor:
          theme.overLight ? const Color(0x33000000) : widget.material.baseTint,
      adaptiveTint: widget.adaptiveTint ?? widget.material.adaptiveTint,
      glassTint: widget.glassTint,
      dimAmount: widget.material.dimAmount,
      satFactor: widget.saturation,
      press: widget.press,
      touchPos: widget.touchPos ?? size.center(Offset.zero),
      touchAmp: widget.touchAmp,
      blurRadius: blurPx,
    );

    if (_cachedFilter == null || _lastParams != params) {
      try {
        _shader ??= GlassLensProgramCache.instantiate();
        final sh = _shader;
        if (sh == null) {
          return _buildFrosted(theme, child);
        }
        params.applyUniforms(sh);
        final sigma = LensShaderParams.q05(params.blurRadius * 0.5);
        final lensFilter = ui.ImageFilter.shader(sh);
        _cachedFilter = sigma > 0.01
            ? ui.ImageFilter.compose(
                outer: lensFilter,
                inner: ui.ImageFilter.blur(
                  sigmaX: sigma,
                  sigmaY: sigma,
                  tileMode: TileMode.clamp,
                ),
              )
            : lensFilter;
        _lastParams = params;
      } catch (_) {
        _shaderRuntimeFailed = true;
        return _buildFrosted(theme, child);
      }
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radii,
        boxShadow: widget.contactShadow
            ? const [
                BoxShadow(
                  color: GlassTokens.contactShadow,
                  blurRadius: 24,
                  offset: Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radii,
        child: BackdropFilter.grouped(
          filter: _cachedFilter!,
          child: child,
        ),
      ),
    );
  }
}
