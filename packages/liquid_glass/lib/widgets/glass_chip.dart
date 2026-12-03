import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../src/glass_material.dart';
import '../src/glass_tokens.dart';
import '../src/liquid_glass_widget.dart';

/// Filter / selector pill chip (`height: 32`, `160ms` checkmark, Signal Blue 40% tint).
class GlassChip extends StatelessWidget {
  const GlassChip({
    super.key,
    required this.label,
    this.icon,
    this.selected = false,
    this.onTap,
    this.showCheckmark = true,
    this.compact = false,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;
  final bool showCheckmark;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    final leadingIcon = selected && showCheckmark ? LucideIcons.check : icon;
    final startPad = leadingIcon != null
        ? (compact ? 6.0 : 8.0)
        : (compact ? 10.0 : 14.0);
    final endPad = compact ? 10.0 : 14.0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Semantics(
        selected: selected,
        button: onTap != null,
        label: label,
        child: SizedBox(
          height: compact ? 30 : 32,
          child: LiquidGlass(
            shape: const GlassShape.pill(),
            glassTint: selected
                ? GlassTokens.signalBlueChipTint
                : const Color(0x00000000),
            padding: EdgeInsets.only(left: startPad, right: endPad),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedSwitcher(
                  duration: theme.reducedMotion
                      ? Duration.zero
                      : GlassTokens.chipCheckDuration,
                  child: leadingIcon != null
                      ? Padding(
                          key: ValueKey(leadingIcon),
                          padding: EdgeInsets.only(right: compact ? 5 : 6),
                          child: Icon(leadingIcon, size: compact ? 14 : 16),
                        )
                      : const SizedBox.shrink(),
                ),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 12 : 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact badge chip for connection pathways (`ATV`, `ADB`, `MIRROR`).
class GlassBadge extends StatelessWidget {
  const GlassBadge({
    super.key,
    required this.label,
    this.active = false,
    this.statusColor,
    this.compact = false,
  });

  final String label;
  final bool active;
  final Color? statusColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    return Container(
      height: compact ? 18 : 20,
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(GlassTokens.radiusPill),
        color: active
            ? theme.accentColor.withValues(alpha: 0.25)
            : const Color(0x00000000),
        border: Border.all(
          color: active ? theme.accentColor : theme.hairlineColor,
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (statusColor != null) ...[
            Container(
              width: compact ? 5 : 6,
              height: compact ? 5 : 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: statusColor,
              ),
            ),
            SizedBox(width: compact ? 4 : 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: compact ? 10 : 11,
              fontWeight: FontWeight.w500,
              color: active ? theme.inkColor : theme.mutedInkColor,
            ),
          ),
        ],
      ),
    );
  }
}
