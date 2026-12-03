import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../src/glass_material.dart';
import '../src/glass_tokens.dart';
import '../src/liquid_glass_widget.dart';

/// Descriptor for an action inside a [GlassCluster].
@immutable
final class GlassClusterItem {
  const GlassClusterItem({
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.onLongPress,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
}

/// Cohesive fused Liquid Glass pill cluster (`Volume − | Mute | +` or
/// `Prev | Play/Pause | Next`) where adjacent segments blend via `smin` in
/// the lens shader and bulge under the pressed button (`DESIGN.md` §7.10).
class GlassCluster extends StatefulWidget {
  const GlassCluster({
    super.key,
    required this.items,
    this.height = 52,
    this.itemWidth = 54,
    this.material = GlassMaterial.regular,
    this.innerPanelMode = false,
  });

  final List<GlassClusterItem> items;
  final double height;
  final double itemWidth;
  final GlassMaterial material;
  final bool innerPanelMode;

  @override
  State<GlassCluster> createState() => _GlassClusterState();
}

class _GlassClusterState extends State<GlassCluster>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pressCtrl;
  int? _pressedIndex;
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

  void _onDown(int index, Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    setState(() {
      _pressedIndex = index;
      _touchPos = box?.globalToLocal(global);
    });
    if (GlassTheme.of(context).reducedMotion) {
      _pressCtrl.value = 1;
    } else {
      _pressCtrl.forward();
    }
  }

  void _onUp([VoidCallback? cb]) {
    _pressCtrl.reverse();
    setState(() => _pressedIndex = null);
    if (cb != null) {
      HapticFeedback.lightImpact();
      cb();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);

    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < widget.items.length; i++) ...[
          SizedBox(
            width: widget.itemWidth,
            height: widget.height,
            child: Semantics(
              button: true,
              label: widget.items[i].semanticLabel,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: widget.items[i].onPressed == null
                    ? null
                    : (d) => _onDown(i, d.globalPosition),
                onTapUp: widget.items[i].onPressed == null
                    ? null
                    : (_) => _onUp(widget.items[i].onPressed),
                onTapCancel: () => _onUp(),
                onLongPress: widget.items[i].onLongPress,
                child: Center(
                  child: Opacity(
                    opacity: widget.items[i].onPressed == null ? 0.38 : 1.0,
                    child: Icon(
                      widget.items[i].icon,
                      size: 22,
                      color: _pressedIndex == i
                          ? theme.inkColor
                          : theme.inkColor.withValues(alpha: 0.92),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (i < widget.items.length - 1)
            Container(
              width: 1,
              height: widget.height * 0.44,
              color: theme.hairlineColor.withValues(alpha: 0.35),
            ),
        ],
      ],
    );

    if (widget.innerPanelMode) {
      return Container(
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(GlassTokens.radiusPill),
          color: theme.overLight
              ? GlassTokens.innerFillLight
              : GlassTokens.innerFillDark,
          border: Border.all(
            color: theme.hairlineColor.withValues(alpha: 0.25),
          ),
        ),
        child: row,
      );
    }

    return AnimatedBuilder(
      animation: _pressCtrl,
      builder: (context, _) {
        final p = Curves.easeOutCubic.transform(_pressCtrl.value);
        // Secondary smin lens tracks the pressed button so the pill visually
        // swells fluidly toward the finger (`blendK = 24`).
        Rect? secondary;
        if (_pressedIndex != null && p > 0.01) {
          final cx = (_pressedIndex! + 0.5) * widget.itemWidth;
          final cy = widget.height / 2;
          secondary = Rect.fromCenter(
            center: Offset(cx, cy),
            width: widget.itemWidth * (0.95 + 0.1 * p),
            height: widget.height * (0.95 + 0.1 * p),
          );
        }

        return SizedBox(
          height: widget.height,
          child: LiquidGlass(
            material: widget.material,
            shape: const GlassShape.pill(),
            press: p,
            touchPos: _touchPos,
            touchAmp: p,
            secondaryShape: secondary,
            secondaryRadius: widget.height / 2,
            blendK: 24,
            child: row,
          ),
        );
      },
    );
  }
}
