import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../src/glass_material.dart';
import '../src/glass_tokens.dart';
import '../src/liquid_glass_widget.dart';

/// Displays a Liquid Glass dialog (`maxWidth: 380`, `radius: 28`, scrim `32%`,
/// backdrop blur `0.6`, enter `250ms` `0.86->1.0`, exit `150ms` `->0.88`).
Future<T?> showGlassDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final glassTheme = GlassTheme.of(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: 'Dismiss',
    barrierColor: GlassTokens.dialogScrim,
    transitionDuration: glassTheme.reducedMotion
        ? GlassTokens.reducedMotionFade
        : GlassTokens.dialogInDuration,
    pageBuilder: (ctx, _, _) => GlassTheme(
      data: glassTheme,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Padding(
            padding: const EdgeInsets.all(GlassTokens.space20),
            child: Material(
              type: MaterialType.transparency,
              child: LiquidGlass(
                shape: const GlassShape.panel(),
                blurAmount: 0.6,
                contactShadow: true,
                padding: const EdgeInsets.all(GlassTokens.space24),
                child: builder(ctx),
              ),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = Curves.easeOutCubic.transform(anim.value);
      final scale = glassTheme.reducedMotion ? 1.0 : (0.86 + 0.14 * curved);
      return BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: 6 * curved,
          sigmaY: 6 * curved,
        ),
        child: FadeTransition(
          opacity: anim,
          child: Transform.scale(scale: scale, child: child),
        ),
      );
    },
  );
}

/// Displays a modal bottom/center sheet styled with Liquid Glass.
Future<T?> showGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final glassTheme = GlassTheme.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: GlassTokens.dialogScrim,
    builder: (ctx) => GlassTheme(
      data: glassTheme,
      child: SafeArea(
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: EdgeInsets.only(
                left: GlassTokens.space16,
                right: GlassTokens.space16,
                bottom: MediaQuery.viewInsetsOf(ctx).bottom + GlassTokens.space16,
              ),
              child: Material(
                type: MaterialType.transparency,
                child: LiquidGlass(
                  shape: const GlassShape.panel(),
                  blurAmount: 0.6,
                  contactShadow: true,
                  padding: const EdgeInsets.all(GlassTokens.space24),
                  child: builder(ctx),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
