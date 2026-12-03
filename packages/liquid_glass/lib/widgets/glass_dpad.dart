import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../src/glass_material.dart';
import '../src/glass_tokens.dart';
import '../src/liquid_glass_widget.dart';
import 'glass_button.dart';

enum DPadDirection { up, down, left, right, center }

/// Liquid Glass remote D-pad (`232` on phone, `260` on desktop) with a
/// separate centered `88` OK lens, localized touch bulge, 450ms -> 8Hz
/// long-press repeat, and optional swipe touchpad mode (`DESIGN.md` §7.2).
class GlassDPad extends StatefulWidget {
  const GlassDPad({
    super.key,
    required this.onDirection,
    this.size = 232,
    this.centerSize = 88,
    this.haptic = true,
    this.innerPanelMode = false,
  });

  final ValueChanged<DPadDirection> onDirection;
  final double size;
  final double centerSize;
  final bool haptic;

  /// When placed inside a desktop glass panel, avoids stacking glass on glass.
  final bool innerPanelMode;

  @override
  State<GlassDPad> createState() => _GlassDPadState();
}

class _GlassDPadState extends State<GlassDPad>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pressCtrl;
  Offset? _touchPos;
  DPadDirection? _activeDir;
  Timer? _repeatStartTimer;
  Timer? _repeatTickTimer;
  Offset? _panStart;
  bool _swiped = false;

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
    _cancelRepeat();
    _pressCtrl.dispose();
    super.dispose();
  }

  DPadDirection _hitDirection(Offset local) {
    final center = Offset(widget.size / 2, widget.size / 2);
    final delta = local - center;
    if (delta.distance <= widget.centerSize / 2 + 6) {
      return DPadDirection.center;
    }
    if (delta.dx.abs() >= delta.dy.abs()) {
      return delta.dx >= 0 ? DPadDirection.right : DPadDirection.left;
    }
    return delta.dy >= 0 ? DPadDirection.down : DPadDirection.up;
  }

  void _startPress(Offset local) {
    _touchPos = local;
    _panStart = local;
    _swiped = false;
    final dir = _hitDirection(local);
    if (dir == DPadDirection.center) return;
    _activeDir = dir;
    _pressCtrl.forward();
    _cancelRepeat();
    _repeatStartTimer = Timer(const Duration(milliseconds: 450), () {
      if (widget.haptic) HapticFeedback.mediumImpact();
      _repeatTickTimer = Timer.periodic(
        const Duration(milliseconds: 125), // 8 Hz repeat
        (_) {
          if (_activeDir != null) {
            widget.onDirection(_activeDir!);
          }
        },
      );
    });
  }

  void _updatePan(Offset local) {
    _touchPos = local;
    final start = _panStart;
    if (start == null || _swiped) return;
    final delta = local - start;
    if (delta.distance > 36) {
      _swiped = true;
      _cancelRepeat();
      final swipeDir = delta.dx.abs() >= delta.dy.abs()
          ? (delta.dx > 0 ? DPadDirection.right : DPadDirection.left)
          : (delta.dy > 0 ? DPadDirection.down : DPadDirection.up);
      if (widget.haptic) HapticFeedback.selectionClick();
      widget.onDirection(swipeDir);
    }
  }

  void _endPress() {
    _cancelRepeat();
    if (!_swiped && _activeDir != null) {
      if (widget.haptic) HapticFeedback.lightImpact();
      widget.onDirection(_activeDir!);
    }
    _activeDir = null;
    _panStart = null;
    _swiped = false;
    _pressCtrl.reverse();
  }

  void _cancelRepeat() {
    _repeatStartTimer?.cancel();
    _repeatStartTimer = null;
    _repeatTickTimer?.cancel();
    _repeatTickTimer = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    final ringRadius = widget.size / 2;
    final chevronOffset = ringRadius - (ringRadius - widget.centerSize / 2) / 2;

    Widget buildChevron(DPadDirection dir, IconData icon, double dx, double dy) {
      final isActive = _activeDir == dir;
      return Positioned(
        left: ringRadius + dx - 14,
        top: ringRadius + dy - 14,
        child: Semantics(
          button: true,
          label: 'D-pad ${dir.name}',
          child: SizedBox(
            width: 28,
            height: 28,
            child: Icon(
              icon,
              size: 22,
              color: isActive ? theme.inkColor : theme.mutedInkColor,
            ),
          ),
        ),
      );
    }

    final ringContent = Stack(
      alignment: Alignment.center,
      children: [
        buildChevron(DPadDirection.up, LucideIcons.chevronUp, 0, -chevronOffset),
        buildChevron(DPadDirection.down, LucideIcons.chevronDown, 0, chevronOffset),
        buildChevron(DPadDirection.left, LucideIcons.chevronLeft, -chevronOffset, 0),
        buildChevron(DPadDirection.right, LucideIcons.chevronRight, chevronOffset, 0),
      ],
    );

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanDown: (d) => _startPress(d.localPosition),
            onPanUpdate: (d) => _updatePan(d.localPosition),
            onPanEnd: (_) => _endPress(),
            onPanCancel: () {
              _cancelRepeat();
              _activeDir = null;
              _pressCtrl.reverse();
            },
            child: AnimatedBuilder(
              animation: _pressCtrl,
              builder: (context, _) {
                final p = Curves.easeOutCubic.transform(_pressCtrl.value);
                if (widget.innerPanelMode) {
                  return Container(
                    width: widget.size,
                    height: widget.size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: theme.overLight
                          ? GlassTokens.innerFillLight
                          : GlassTokens.innerFillDark,
                      border: Border.all(
                        color: theme.hairlineColor.withValues(alpha: 0.28),
                      ),
                    ),
                    child: ringContent,
                  );
                }
                return SizedBox(
                  width: widget.size,
                  height: widget.size,
                  child: LiquidGlass(
                    shape: const GlassShape.circle(),
                    press: p,
                    touchPos: _touchPos,
                    touchAmp: p,
                    pressScale:
                        theme.reducedMotion ? 1.0 : (1.0 - 0.02 * p),
                    child: ringContent,
                  ),
                );
              },
            ),
          ),
          // Separate center OK lens with 12px visual gap.
          if (widget.innerPanelMode)
            GlassInnerButton(
              width: widget.centerSize,
              height: widget.centerSize,
              borderRadius: math.max(widget.centerSize / 2, 44),
              accent: true,
              semanticLabel: 'OK',
              onPressed: () {
                if (widget.haptic) HapticFeedback.lightImpact();
                widget.onDirection(DPadDirection.center);
              },
              child: const Text(
                'OK',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            )
          else
            GlassButton(
              circular: true,
              size: widget.centerSize,
              haptic: widget.haptic,
              semanticLabel: 'OK',
              onPressed: () => widget.onDirection(DPadDirection.center),
              child: const Text(
                'OK',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }
}
