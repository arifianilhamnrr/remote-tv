import 'package:flutter/widgets.dart';

import '../src/glass_material.dart';
import '../src/glass_tokens.dart';
import '../src/liquid_glass_widget.dart';

enum GlassListStyle { merged, separated }

/// Row inside a [GlassListGroup] (`DESIGN.md` §7.6).
class GlassListItem extends StatelessWidget {
  const GlassListItem({
    super.key,
    this.leading,
    required this.headline,
    this.supportingText,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.badges,
    this.compact = false,
  });

  final Widget? leading;
  final String headline;
  final String? supportingText;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? badges;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    final gap = compact ? GlassTokens.space8 : GlassTokens.space12;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? GlassTokens.space12 : GlassTokens.space16,
          vertical: compact ? 10 : GlassTokens.space12,
        ),
        child: Row(
          children: [
            if (leading != null) ...[
              leading!,
              SizedBox(width: gap),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    headline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 14 : 15,
                      fontWeight: FontWeight.w600,
                      color: theme.inkColor,
                    ),
                  ),
                  if (supportingText != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      supportingText!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 12 : 13,
                        color: theme.mutedInkColor,
                      ),
                    ),
                  ],
                  if (badges != null) ...[
                    const SizedBox(height: 6),
                    badges!,
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              SizedBox(width: gap),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

/// M3-style grouped list (`merged` panel radius 28 with hairline dividers, or
/// `separated` cards with 8px gap).
class GlassListGroup extends StatelessWidget {
  const GlassListGroup({
    super.key,
    required this.items,
    this.style = GlassListStyle.merged,
    this.spacing = GlassTokens.space8,
    this.useSolidRows = false,
  });

  final List<Widget> items;
  final GlassListStyle style;
  final double spacing;

  /// Use solid `Deep Zinc` cards when rendering long lists (`DESIGN.md` §7.6).
  final bool useSolidRows;

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    if (items.isEmpty) return const SizedBox.shrink();

    if (style == GlassListStyle.merged) {
      return LiquidGlass(
        shape: const GlassShape.panel(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              items[i],
              if (i < items.length - 1)
                Container(
                  height: 1,
                  margin: const EdgeInsets.symmetric(horizontal: GlassTokens.space16),
                  color: theme.hairlineColor.withValues(alpha: 0.35),
                ),
            ],
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (useSolidRows)
            Container(
              decoration: BoxDecoration(
                color: theme.overLight
                    ? GlassTokens.opaqueLight
                    : GlassTokens.deepZinc,
                borderRadius: BorderRadius.circular(GlassTokens.radiusInner),
                border: Border.all(
                  color: theme.hairlineColor.withValues(alpha: 0.25),
                ),
              ),
              child: items[i],
            )
          else
            LiquidGlass(
              shape: const GlassShape.rounded(GlassTokens.radiusInner),
              child: items[i],
            ),
          if (i < items.length - 1) SizedBox(height: spacing),
        ],
      ],
    );
  }
}

/// Progressive scroll-edge scrim/blur effect (`ScrollEdgeBlurView` in reference).
class ScrollEdgeBlur extends StatelessWidget {
  const ScrollEdgeBlur({
    super.key,
    this.height = 36,
    this.fromTop = true,
  });

  final double height;
  final bool fromTop;

  @override
  Widget build(BuildContext context) {
    final base = GlassTheme.of(context).overLight
        ? GlassTokens.paperMist
        : GlassTokens.livingRoomNight;

    return IgnorePointer(
      child: Container(
        height: height,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: fromTop ? Alignment.topCenter : Alignment.bottomCenter,
            end: fromTop ? Alignment.bottomCenter : Alignment.topCenter,
            colors: [
              base.withValues(alpha: 0.85),
              base.withValues(alpha: 0.0),
            ],
          ),
        ),
      ),
    );
  }
}
