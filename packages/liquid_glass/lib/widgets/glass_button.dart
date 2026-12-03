import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../src/glass_material.dart';
import '../src/glass_tokens.dart';
import '../src/liquid_glass_widget.dart';

/// Interactive Liquid Glass button (`LiquidGlassButton` in reference).
///
/// Supports icon-only circular (56px), pill (`padding: 26/14`), and accented
/// Signal Blue variants with 180ms/320ms liquid press feedback.
class GlassButton extends StatefulWidget {
  const GlassButton({
    super.key,
    required this.onPressed,
    this.onLongPress,
    this.icon,
    this.label,
    this.child,
    this.material = GlassMaterial.regular,
    this.accent = false,
    this.circular = false,
    this.size = 56,
    this.haptic = true,
    this.contactShadow = false,
    this.semanticLabel,
  });

  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final IconData? icon;
  final String? label;
  final Widget? child;
  final GlassMaterial material;
  final bool accent;
  final bool circular;
  final double size;
  final bool haptic;
  final bool contactShadow;
  final String? semanticLabel;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pressCtrl;
  Offset? _touchPos;

  @override
  void initState() {
    super.initState();
    _pressCtrl = AnimationController(
      vsync: this,
      duration: GlassTokens.pressInDuration,
      reverseDuration: GlassTokens.pressOutDuration,
    );
  }

  @override
  void dispose() {
    _pressCtrl.dispose();
    super.dispose();
  }

  bool get _enabled => widget.onPressed != null || widget.onLongPress != null;

  void _setPressed(bool down, [Offset? pos]) {
    if (!_enabled) return;
    if (pos != null) _touchPos = pos;
    final reduced = GlassTheme.of(context).reducedMotion;
    if (reduced) {
      _pressCtrl.value = down ? 1.0 : 0.0;
    } else if (down) {
      _pressCtrl.forward();
    } else {
      _pressCtrl.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    final isCircular = widget.circular || (widget.label == null && widget.child == null);

    Widget inner = widget.child ??
        Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.icon != null) Icon(widget.icon, size: 22),
            if (widget.icon != null && widget.label != null)
              const SizedBox(width: GlassTokens.space8),
            if (widget.label != null)
              Flexible(
                child: Text(
                  widget.label!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          ],
        );

    if (!_enabled) {
      inner = Opacity(opacity: 0.38, child: inner);
    }

    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.semanticLabel ?? widget.label,
      child: FocusableActionDetector(
        enabled: _enabled,
        onShowFocusHighlight: (_) => setState(() {}),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _enabled ? (d) => _setPressed(true, d.localPosition) : null,
          onTapUp: _enabled
              ? (_) {
                  _setPressed(false);
                  if (widget.haptic) HapticFeedback.lightImpact();
                  widget.onPressed?.call();
                }
              : null,
          onTapCancel: _enabled ? () => _setPressed(false) : null,
          onLongPress: _enabled && widget.onLongPress != null
              ? () {
                  if (widget.haptic) HapticFeedback.mediumImpact();
                  widget.onLongPress!();
                }
              : null,
          child: AnimatedBuilder(
            animation: _pressCtrl,
            builder: (context, _) {
              final p = Curves.easeOutCubic.transform(_pressCtrl.value);
              final scale = theme.reducedMotion ? 1.0 : (1.0 - 0.05 * p);
              return SizedBox(
                width: isCircular ? widget.size : null,
                height: isCircular ? widget.size : null,
                child: LiquidGlass(
                  material: widget.material,
                  shape: isCircular
                      ? const GlassShape.circle()
                      : const GlassShape.pill(),
                  glassTint: widget.accent
                      ? GlassTokens.signalBlueGlassTint
                      : const Color(0x00000000),
                  press: p,
                  touchPos: _touchPos,
                  touchAmp: p,
                  pressScale: scale,
                  contactShadow: widget.contactShadow,
                  padding: isCircular
                      ? EdgeInsets.zero
                      : const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
                  child: Center(widthFactor: isCircular ? null : 1, child: inner),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Circular 56px Liquid Glass FAB (`LiquidGlassFab` in reference).
class GlassFab extends StatelessWidget {
  const GlassFab({
    super.key,
    required this.icon,
    required this.onPressed,
    this.semanticLabel,
    this.accent = false,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return GlassButton(
      onPressed: onPressed,
      icon: icon,
      circular: true,
      size: 56,
      accent: accent,
      contactShadow: true,
      semanticLabel: semanticLabel,
    );
  }
}

/// Inner button placed INSIDE a solid/glass desktop control panel so glass is
/// never stacked over glass (`DESIGN.md` §1.3 & §8.2).
class GlassInnerButton extends StatefulWidget {
  const GlassInnerButton({
    super.key,
    required this.onPressed,
    this.onLongPress,
    required this.child,
    this.width,
    this.height = 48,
    this.borderRadius = GlassTokens.radiusInner,
    this.accent = false,
    this.semanticLabel,
  });

  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final Widget child;
  final double? width;
  final double height;
  final double borderRadius;
  final bool accent;
  final String? semanticLabel;

  @override
  State<GlassInnerButton> createState() => _GlassInnerButtonState();
}

class _GlassInnerButtonState extends State<GlassInnerButton> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    final baseFill = widget.accent
        ? GlassTokens.signalBlueGlassTint
        : (theme.overLight
            ? GlassTokens.innerFillLight
            : GlassTokens.innerFillDark);
    final fill = _pressed
        ? baseFill.withValues(alpha: (baseFill.a + 0.14).clamp(0.0, 1.0))
        : _hovered
            ? baseFill.withValues(alpha: (baseFill.a + 0.06).clamp(0.0, 1.0))
            : baseFill;

    return Semantics(
      button: true,
      label: widget.semanticLabel,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) {
            setState(() => _pressed = false);
            widget.onPressed?.call();
          },
          onTapCancel: () => setState(() => _pressed = false),
          onLongPress: widget.onLongPress,
          child: AnimatedScale(
            scale: _pressed && !theme.reducedMotion ? 0.96 : 1.0,
            duration: GlassTokens.pressInDuration,
            child: Container(
              width: widget.width,
              height: widget.height,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(widget.borderRadius),
                border: Border.all(
                  color: theme.hairlineColor.withValues(alpha: 0.25),
                  width: 1,
                ),
              ),
              child: IconTheme.merge(
                data: IconThemeData(color: theme.inkColor, size: 22),
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: theme.inkColor),
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
