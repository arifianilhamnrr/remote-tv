import 'package:flutter/widgets.dart';

import '../src/glass_material.dart';
import '../src/glass_tokens.dart';
import '../src/liquid_glass_widget.dart';

/// Horizontal Liquid Glass slider (`height: 6` clear track, `28 -> 34` lens thumb).
class GlassSlider extends StatefulWidget {
  const GlassSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 1,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final double min;
  final double max;

  @override
  State<GlassSlider> createState() => _GlassSliderState();
}

class _GlassSliderState extends State<GlassSlider> {
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    final span = (widget.max - widget.min).abs();
    final norm = span > 0
        ? ((widget.value - widget.min) / span).clamp(0.0, 1.0)
        : 0.0;
    final thumbSize = _dragging ? 34.0 : 28.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 240.0;
        final travel = (width - thumbSize).clamp(1.0, double.infinity);

        void updateAt(double dx) {
          final nextNorm = ((dx - thumbSize / 2) / travel).clamp(0.0, 1.0);
          widget.onChanged(widget.min + nextNorm * span);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) {
            setState(() => _dragging = true);
            updateAt(d.localPosition.dx);
          },
          onHorizontalDragUpdate: (d) => updateAt(d.localPosition.dx),
          onHorizontalDragEnd: (_) => setState(() => _dragging = false),
          onTapDown: (d) => updateAt(d.localPosition.dx),
          child: SizedBox(
            height: 44,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: 6,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(GlassTokens.radiusPill),
                    color: theme.hairlineColor.withValues(alpha: 0.3),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: norm,
                  child: Container(
                    height: 6,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(GlassTokens.radiusPill),
                      color: theme.accentColor,
                    ),
                  ),
                ),
                Positioned(
                  left: norm * travel,
                  child: AnimatedContainer(
                    duration: theme.reducedMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 140),
                    width: thumbSize,
                    height: thumbSize,
                    child: LiquidGlass(
                      shape: const GlassShape.circle(),
                      press: _dragging ? 1.0 : 0.0,
                      contactShadow: true,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Vertical iOS Control Center volume slider (`72 × 180` capsule, white fill
/// rising from bottom, speaker icon anchored at base; `DESIGN.md` §7.9).
class GlassVerticalVolumeSlider extends StatelessWidget {
  const GlassVerticalVolumeSlider({
    super.key,
    required this.value,
    required this.onChanged,
    required this.icon,
    this.width = 72,
    this.height = 180,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final IconData icon;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final norm = value.clamp(0.0, 1.0);
    void updateAt(double dy) {
      onChanged((1.0 - (dy / height)).clamp(0.0, 1.0));
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: (d) => updateAt(d.localPosition.dy),
      onVerticalDragUpdate: (d) => updateAt(d.localPosition.dy),
      onTapDown: (d) => updateAt(d.localPosition.dy),
      child: SizedBox(
        width: width,
        height: height,
        child: LiquidGlass(
          shape: const GlassShape.rounded(GlassTokens.radiusPanel),
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              FractionallySizedBox(
                heightFactor: norm,
                widthFactor: 1,
                child: Container(
                  color: const Color(0xE6FFFFFF),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Icon(
                  icon,
                  size: 24,
                  color: norm > 0.2 ? GlassTokens.darkInk : GlassTokens.glassInk,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Liquid Glass toggle switch (`52 × 32` track, lens thumb, Signal Blue when on).
class GlassSwitch extends StatelessWidget {
  const GlassSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    return Semantics(
      toggled: value,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: SizedBox(
          width: 52,
          height: 32,
          child: LiquidGlass(
            shape: const GlassShape.pill(),
            glassTint: value
                ? GlassTokens.signalBlueChipTint
                : const Color(0x00000000),
            padding: const EdgeInsets.all(3),
            child: AnimatedAlign(
              duration: theme.reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: const SizedBox(
                width: 26,
                height: 26,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: GlassTokens.glassInk,
                    boxShadow: [
                      BoxShadow(
                        color: GlassTokens.contactShadow,
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
