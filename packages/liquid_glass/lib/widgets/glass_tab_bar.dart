import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import '../src/glass_material.dart';
import '../src/glass_tokens.dart';
import '../src/liquid_glass_widget.dart';

/// Item descriptor for [GlassTabBar].
@immutable
final class GlassTabItem {
  const GlassTabItem({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;
}

/// Floating pill tab bar with stretchable liquid droplet indicator (`380ms`
/// stretch, vertical volume squash `1 - stretch * 0.55`, drag-to-scrub `1.06x`),
/// directly mirroring `LiquidGlassTabBar.kt` from the reference repo.
class GlassTabBar extends StatefulWidget {
  const GlassTabBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.selectedTint,
  });

  final List<GlassTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Color? selectedTint;

  @override
  State<GlassTabBar> createState() => _GlassTabBarState();
}

class _GlassTabBarState extends State<GlassTabBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  double _startX = 0;
  double _targetX = 0;
  double _currentX = 0;
  double _stretch = 0;
  bool _dragging = false;
  double _tabWidth = 80;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController.unbounded(vsync: this)
      ..addListener(_onAnimTick);
  }

  @override
  void didUpdateWidget(GlassTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex && !_dragging) {
      _animateTo(widget.selectedIndex);
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _onAnimTick() {
    if (mounted) setState(() {});
  }

  void _animateTo(int index) {
    final target = index * _tabWidth;
    if (GlassTheme.of(context).reducedMotion) {
      _currentX = target;
      _startX = target;
      _targetX = target;
      _stretch = 0;
      return;
    }
    _startX = _currentX;
    _targetX = target;
    final dist = (_targetX - _startX).abs();
    _stretch = _tabWidth > 0
        ? 0.22 * math.min(1.0, dist / (_tabWidth * 3))
        : 0.0;
    _anim.animateWith(
      SpringSimulation(GlassTokens.dropletSpring, 0, 1, 0),
    );
  }

  double _clampX(double x, double scaleX, double rowWidth) {
    final bulge = (scaleX - 1.0) * _tabWidth / 2.0;
    final minX = bulge;
    final maxX = rowWidth - _tabWidth - bulge;
    if (minX <= maxX) {
      return x.clamp(minX, maxX);
    }
    return (rowWidth - _tabWidth) / 2.0;
  }

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    final selectedColor = widget.selectedTint ?? theme.inkColor;
    final normalColor = theme.mutedInkColor;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : 360.0;
        const pad = GlassTokens.space4;
        final rowWidth = math.max(maxW - pad * 2, 1.0);
        final count = math.max(widget.items.length, 1);
        _tabWidth = rowWidth / count;

        if (!_anim.isAnimating && !_dragging) {
          _currentX = widget.selectedIndex * _tabWidth;
        }

        double dropletX;
        double scaleX = 1.0;
        double scaleY = 1.0;

        if (_dragging) {
          scaleX = 1.06;
          scaleY = 1.06;
          dropletX = _clampX(_currentX, scaleX, rowWidth);
        } else if (_anim.isAnimating) {
          final t = _anim.value;
          final s = math.sin(math.pi * math.min(t.clamp(0.0, 1.0) * 1.15, 1.0));
          scaleX = 1.0 + _stretch * s;
          scaleY = 1.0 - _stretch * 0.55 * s;
          final rawX = _startX + (_targetX - _startX) * t;
          dropletX = _clampX(rawX, scaleX, rowWidth);
          _currentX = dropletX;
        } else {
          dropletX = widget.selectedIndex * _tabWidth;
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) {
            _anim.stop();
            setState(() {
              _dragging = true;
              _currentX = d.localPosition.dx - pad - _tabWidth / 2;
            });
          },
          onHorizontalDragUpdate: (d) {
            setState(() {
              _currentX = d.localPosition.dx - pad - _tabWidth / 2;
            });
          },
          onHorizontalDragEnd: (_) {
            final center = _currentX + _tabWidth / 2;
            final nearest = (center / _tabWidth).floor().clamp(0, count - 1);
            setState(() => _dragging = false);
            widget.onSelected(nearest);
            _animateTo(nearest);
          },
          child: LiquidGlass(
            shape: const GlassShape.pill(),
            padding: const EdgeInsets.all(pad),
            contactShadow: true,
            child: SizedBox(
              height: 54,
              child: Stack(
                children: [
                  Positioned(
                    left: dropletX,
                    top: 0,
                    bottom: 0,
                    width: _tabWidth,
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.diagonal3Values(scaleX, scaleY, 1),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(GlassTokens.radiusPill),
                          color: theme.overLight
                              ? const Color(0x1C000000)
                              : const Color(0x26FFFFFF),
                          border: Border.all(
                            color: const Color(0x30FFFFFF),
                            width: 1,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < widget.items.length; i++)
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              if (i != widget.selectedIndex) {
                                widget.onSelected(i);
                                _animateTo(i);
                              }
                            },
                            child: Semantics(
                              selected: i == widget.selectedIndex,
                              button: true,
                              label: widget.items[i].label,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      widget.items[i].icon,
                                      size: 20,
                                      color: i == widget.selectedIndex
                                          ? selectedColor
                                          : normalColor,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      widget.items[i].label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w500,
                                        color: i == widget.selectedIndex
                                            ? selectedColor
                                            : normalColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
