import 'dart:async';

import 'package:flutter/widgets.dart';

import '../src/glass_material.dart';
import '../src/glass_tokens.dart';
import '../src/liquid_glass_widget.dart';

/// Floating Liquid Glass toast (`LiquidGlassToast` in reference):
/// `blurAmount: 0.25`, enter `260ms` (`0.94 -> 1.0`, slide 24), exit `180ms`,
/// `minHeight: 44`, `maxWidth: 320`, `bottomOffset: 64`.
final class GlassToast {
  GlassToast._();

  static OverlayEntry? _activeEntry;
  static Timer? _dismissTimer;

  static void show(
    BuildContext context, {
    required String message,
    IconData? icon,
    Duration duration = const Duration(milliseconds: 2200),
    double bottomOffset = 88,
  }) {
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;

    _dismissTimer?.cancel();
    _activeEntry?.remove();
    _activeEntry = null;

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _ToastHost(
        message: message,
        icon: icon,
        bottomOffset: bottomOffset,
        onFinishDismiss: () {
          if (_activeEntry == entry) {
            entry.remove();
            _activeEntry = null;
          }
        },
      ),
    );
    _activeEntry = entry;
    overlay.insert(entry);

    _dismissTimer = Timer(duration, () {
      if (_activeEntry == entry) {
        entry.remove();
        _activeEntry = null;
      }
    });
  }
}

class _ToastHost extends StatefulWidget {
  const _ToastHost({
    required this.message,
    required this.icon,
    required this.bottomOffset,
    required this.onFinishDismiss,
  });

  final String message;
  final IconData? icon;
  final double bottomOffset;
  final VoidCallback onFinishDismiss;

  @override
  State<_ToastHost> createState() => _ToastHostState();
}

class _ToastHostState extends State<_ToastHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: GlassTokens.toastInDuration,
      reverseDuration: GlassTokens.toastOutDuration,
    )..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = GlassTheme.of(context).reducedMotion;
    return Positioned(
      left: 16,
      right: 16,
      bottom: widget.bottomOffset,
      child: IgnorePointer(
        child: Center(
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (context, child) {
              final t = Curves.easeOutCubic.transform(_ctrl.value);
              final scale = reduced ? 1.0 : (0.94 + 0.06 * t);
              final dy = reduced ? 0.0 : (24.0 * (1.0 - t));
              return Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset(0, dy),
                  child: Transform.scale(scale: scale, child: child),
                ),
              );
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44, maxWidth: 320),
              child: LiquidGlass(
                shape: const GlassShape.pill(),
                blurAmount: 0.25,
                contactShadow: true,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.icon != null) ...[
                      Icon(widget.icon, size: 20),
                      const SizedBox(width: 10),
                    ],
                    Flexible(
                      child: Text(
                        widget.message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
