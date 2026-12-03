import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass/liquid_glass.dart';

import '../../services/session/session_manager.dart';

/// Textured, rich backdrop for Liquid Glass refraction (`DESIGN.md` §3.4).
///
/// Renders either the TV's ambient frame (scaled 1.4x, blurred 40px, darkened
/// 35%) with a 600ms crossfade, or a bespoke abstract organic mesh with subtle
/// grain when no TV frame is available yet (never a flat gradient).
class AmbientBackdrop extends ConsumerWidget {
  const AmbientBackdrop({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ambientBytes = session.ambientBackdrop;

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: isDark ? GlassTokens.livingRoomNight : GlassTokens.paperMist,
        ),
        AnimatedSwitcher(
          duration: GlassTokens.ambientCrossfadeDuration,
          child: ambientBytes != null
              ? Transform.scale(
                  key: ValueKey(ambientBytes.length),
                  scale: 1.4,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.memory(
                        ambientBytes,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      ),
                      BackdropFilter(
                        filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                        child: ColoredBox(
                          color: isDark
                              ? const Color(0x590B0B0E)
                              : const Color(0x40EEF0F4),
                        ),
                      ),
                    ],
                  ),
                )
              : CustomPaint(
                  key: const ValueKey('organic-mesh'),
                  painter: _OrganicAmbientPainter(isDark: isDark),
                  child: const SizedBox.expand(),
                ),
        ),
        if (child != null) child!,
      ],
    );
  }
}

class _OrganicAmbientPainter extends CustomPainter {
  const _OrganicAmbientPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Rich dark-room ambient orbs & geometric light bands so refraction visibly
    // bends edges across the glass bevel even before mirror starts.
    final orbs = <(Offset center, double r, Color color)>[
      (
        Offset(size.width * 0.22, size.height * 0.24),
        size.longestSide * 0.42,
        isDark ? const Color(0x664A8FE7) : const Color(0x554A8FE7),
      ),
      (
        Offset(size.width * 0.82, size.height * 0.36),
        size.longestSide * 0.36,
        isDark ? const Color(0x553FB37F) : const Color(0x443FB37F),
      ),
      (
        Offset(size.width * 0.38, size.height * 0.78),
        size.longestSide * 0.40,
        isDark ? const Color(0x44E0A43A) : const Color(0x33E0A43A),
      ),
      (
        Offset(size.width * 0.72, size.height * 0.82),
        size.longestSide * 0.32,
        isDark ? const Color(0x552E5A9E) : const Color(0x448AB4F8),
      ),
    ];

    for (final (center, radius, color) in orbs) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    // Crisp subtle architectural horizon arcs so lens refraction bends visible lines.
    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = isDark ? const Color(0x1EFFFFFF) : const Color(0x1E000000);

    for (var i = 0; i < 6; i++) {
      final y = rect.height * (0.18 + i * 0.13);
      final path = Path()
        ..moveTo(-40, y)
        ..quadraticBezierTo(
          rect.width * 0.5,
          y + (i.isEven ? -36 : 36),
          rect.width + 40,
          y - 12,
        );
      canvas.drawPath(path, linePaint);
    }
  }

  @override
  bool shouldRepaint(_OrganicAmbientPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
