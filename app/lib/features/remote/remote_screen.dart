import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass/liquid_glass.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/connection_status.dart';
import '../../domain/models/remote_key.dart';
import '../../domain/models/tv_device.dart';
import '../../services/session/session_manager.dart';
import '../mirror/mirror_screen.dart';
import '../pairing/pairing_sheets.dart';

/// Main phone/tablet remote control screen (`DESIGN.md` §8.1).
class RemoteScreen extends ConsumerStatefulWidget {
  const RemoteScreen({
    super.key,
    required this.onOpenDevices,
    required this.onOpenSettings,
    required this.onOpenTools,
  });

  final VoidCallback onOpenDevices;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenTools;

  @override
  ConsumerState<RemoteScreen> createState() => _RemoteScreenState();
}

class _RemoteScreenState extends ConsumerState<RemoteScreen> {
  int _lastImePrompt = 0;
  bool _showMobileMirror = true;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final s = AppStrings(settings.localeCode);
    final session = ref.watch(sessionProvider);
    final theme = GlassTheme.of(context);
    final device = session.device;
    final size = MediaQuery.sizeOf(context);
    final isTinyPhone = size.width < 395 || size.height < 720;

    // Auto-open keyboard sheet when TV requests IME input.
    if (session.imePromptCount > _lastImePrompt) {
      _lastImePrompt = session.imePromptCount;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(showTvKeyboardModal(context, ref, s));
      });
    }

    final dotColor = session.hasAnyRemote
        ? GlassTokens.linkGreen
        : (session.atv.isBusy || session.adb.isBusy)
            ? GlassTokens.amberWait
            : theme.mutedInkColor;

    final hPad = isTinyPhone ? 14.0 : 20.0;
    final btnSize = isTinyPhone ? 36.0 : 42.0;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(hPad, isTinyPhone ? 10 : 14, hPad, 96),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(shape: BoxShape.circle, color: dotColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  onTap: widget.onOpenDevices,
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          device?.name ?? s.noActiveTv,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: isTinyPhone ? 18 : 22,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.3,
                            color: theme.inkColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(LucideIcons.chevronDown, size: 16, color: theme.mutedInkColor),
                    ],
                  ),
                ),
              ),
              GlassButton(
                icon: LucideIcons.wrench,
                circular: true,
                size: btnSize,
                semanticLabel: s.toolsTitle,
                onPressed: widget.onOpenTools,
              ),
              const SizedBox(width: 6),
              GlassButton(
                icon: LucideIcons.settings,
                circular: true,
                size: btnSize,
                semanticLabel: s.settingsTitle,
                onPressed: widget.onOpenSettings,
              ),
            ],
          ),
          SizedBox(height: isTinyPhone ? 6 : 8),
          Row(
            children: [
              Expanded(
                child: _PathBadgesRow(
                  session: session,
                  device: device,
                  compact: isTinyPhone,
                ),
              ),
              const SizedBox(width: 8),
              GlassChip(
                icon: _showMobileMirror ? LucideIcons.chevronUp : LucideIcons.cast,
                label: s.tabMirror,
                selected: _showMobileMirror,
                showCheckmark: false,
                compact: true,
                onTap: () => setState(() => _showMobileMirror = !_showMobileMirror),
              ),
            ],
          ),
          if (session.adb.status == TransportStatus.awaitingUser) ...[
            SizedBox(height: isTinyPhone ? 8 : 12),
            _AdbAuthBanner(
              strings: s,
              onRetry: device == null
                  ? null
                  : () => ref.read(sessionProvider.notifier).connectAdb(device),
            ),
          ],
          if (_showMobileMirror) ...[
            SizedBox(height: isTinyPhone ? 8 : 12),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: MirrorScreen(
                  embedded: true,
                  compact: true,
                  onKeyboard: () => showTvKeyboardModal(context, ref, s),
                ),
              ),
            ),
          ],
          SizedBox(height: isTinyPhone ? 10 : 14),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: RemoteControlPad(
                strings: s,
                haptic: settings.hapticFeedback,
                dpadSize: isTinyPhone ? 180 : 216,
                innerPanelMode: false,
                compact: isTinyPhone,
                onOpenKeyboard: () => showTvKeyboardModal(context, ref, s),
                onOpenNumpad: () => _showNumpadSheet(context, ref, s),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable D-pad + action buttons + inline keyboard + volume/media clusters +
/// favorite app shortcuts used on phone, tablet, and desktop split view.
class RemoteControlPad extends ConsumerStatefulWidget {
  const RemoteControlPad({
    super.key,
    required this.strings,
    required this.haptic,
    required this.dpadSize,
    required this.innerPanelMode,
    required this.onOpenKeyboard,
    this.compact = false,
    this.onOpenNumpad,
  });

  final AppStrings strings;
  final bool haptic;
  final double dpadSize;
  final bool innerPanelMode;
  final bool compact;
  final VoidCallback onOpenKeyboard;
  final VoidCallback? onOpenNumpad;

  @override
  ConsumerState<RemoteControlPad> createState() => _RemoteControlPadState();
}

class _RemoteControlPadState extends ConsumerState<RemoteControlPad> {
  final TextEditingController _inlineTextCtrl = TextEditingController();

  @override
  void dispose() {
    _inlineTextCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitInlineText() async {
    final mgr = ref.read(sessionProvider.notifier);
    final text = _inlineTextCtrl.text;
    if (text.isNotEmpty) {
      await mgr.sendText(text);
      _inlineTextCtrl.clear();
      if (mounted) setState(() {});
    } else {
      await mgr.sendKey(RemoteKey.enter);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final favorites =
        ref.watch(favoriteAppsProvider).where((a) => a.isFavorite).toList();
    final mgr = ref.read(sessionProvider.notifier);
    final vol = session.volumeInfo;
    final theme = GlassTheme.of(context);
    final compact = widget.compact;
    final inner = widget.innerPanelMode;
    final actionSize = compact ? 42.0 : (inner ? 48.0 : 50.0);
    final iconSize = compact ? 18.0 : 20.0;
    final centerSize = widget.dpadSize <= 190 ? 68.0 : 84.0;
    final clusterW = inner ? 42.0 : (compact ? 40.0 : 46.0);
    final clusterH = compact ? 42.0 : 48.0;

    Widget iconAction(IconData icon, RemoteKey key, String label) {
      if (inner) {
        return GlassInnerButton(
          width: 52,
          height: actionSize,
          semanticLabel: label,
          onPressed: () => mgr.sendKey(key),
          child: Icon(icon, size: iconSize),
        );
      }
      return GlassButton(
        icon: icon,
        circular: true,
        size: actionSize,
        haptic: widget.haptic,
        semanticLabel: label,
        onPressed: () => mgr.sendKey(key),
      );
    }

    Widget keyboardBtn() {
      if (inner) {
        return GlassInnerButton(
          width: 52,
          height: actionSize,
          semanticLabel: 'Keyboard',
          onPressed: widget.onOpenKeyboard,
          child: Icon(LucideIcons.keyboard, size: iconSize),
        );
      }
      return GlassButton(
        icon: LucideIcons.keyboard,
        circular: true,
        size: actionSize,
        haptic: widget.haptic,
        semanticLabel: 'Keyboard',
        onPressed: widget.onOpenKeyboard,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            iconAction(LucideIcons.power, RemoteKey.power, 'Power'),
            if (widget.onOpenNumpad != null)
              GlassChip(
                icon: LucideIcons.hash,
                label: widget.strings.numpad,
                showCheckmark: false,
                compact: compact || inner,
                onTap: widget.onOpenNumpad,
              ),
            keyboardBtn(),
          ],
        ),
        SizedBox(height: compact ? 10 : 14),
        GlassDPad(
          size: widget.dpadSize,
          centerSize: centerSize,
          haptic: widget.haptic,
          innerPanelMode: inner,
          onDirection: (dir) {
            final key = switch (dir) {
              DPadDirection.up => RemoteKey.dpadUp,
              DPadDirection.down => RemoteKey.dpadDown,
              DPadDirection.left => RemoteKey.dpadLeft,
              DPadDirection.right => RemoteKey.dpadRight,
              DPadDirection.center => RemoteKey.dpadCenter,
            };
            unawaited(mgr.sendKey(key));
          },
        ),
        SizedBox(height: compact ? 10 : 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            iconAction(LucideIcons.undo2, RemoteKey.back, 'Back'),
            iconAction(LucideIcons.house, RemoteKey.home, 'Home'),
            iconAction(LucideIcons.menu, RemoteKey.menu, 'Menu'),
          ],
        ),
        SizedBox(height: compact ? 10 : 14),
        Wrap(
          spacing: compact ? 8 : 10,
          runSpacing: compact ? 8 : 10,
          alignment: WrapAlignment.center,
          children: [
            GlassCluster(
              innerPanelMode: inner,
              itemWidth: clusterW,
              height: clusterH,
              items: [
                GlassClusterItem(
                  icon: LucideIcons.volume1,
                  semanticLabel: 'Volume down',
                  onPressed: () => mgr.sendKey(RemoteKey.volumeDown),
                ),
                GlassClusterItem(
                  icon: LucideIcons.volumeX,
                  semanticLabel: 'Mute',
                  onPressed: () => mgr.sendKey(RemoteKey.volumeMute),
                ),
                GlassClusterItem(
                  icon: LucideIcons.volume2,
                  semanticLabel: 'Volume up',
                  onPressed: () => mgr.sendKey(RemoteKey.volumeUp),
                ),
              ],
            ),
            GlassCluster(
              innerPanelMode: inner,
              itemWidth: clusterW,
              height: clusterH,
              items: [
                GlassClusterItem(
                  icon: LucideIcons.skipBack,
                  semanticLabel: 'Previous',
                  onPressed: () => mgr.sendKey(RemoteKey.mediaPrev),
                ),
                GlassClusterItem(
                  icon: LucideIcons.play,
                  semanticLabel: 'Play/Pause',
                  onPressed: () => mgr.sendKey(RemoteKey.playPause),
                ),
                GlassClusterItem(
                  icon: LucideIcons.skipForward,
                  semanticLabel: 'Next',
                  onPressed: () => mgr.sendKey(RemoteKey.mediaNext),
                ),
              ],
            ),
          ],
        ),
        SizedBox(height: compact ? 10 : 12),
        // Inline TV keyboard input bar for immediate text typing, Backspace, and Enter.
        Container(
          height: compact ? 36 : 40,
          padding: const EdgeInsets.only(left: 12, right: 4),
          decoration: BoxDecoration(
            color: theme.overLight
                ? GlassTokens.innerFillLight
                : GlassTokens.innerFillDark,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: theme.hairlineColor.withValues(alpha: 0.45),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _inlineTextCtrl,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => unawaited(_submitInlineText()),
                  style: TextStyle(
                    fontSize: compact ? 12 : 13,
                    color: theme.inkColor,
                  ),
                  textInputAction: TextInputAction.send,
                  decoration: InputDecoration(
                    hintText: widget.strings.sendTextHint,
                    hintStyle: TextStyle(
                      fontSize: compact ? 12 : 13,
                      color: theme.mutedInkColor,
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                tooltip: widget.strings.isId ? 'Hapus' : 'Backspace',
                icon: Icon(
                  LucideIcons.delete,
                  size: 16,
                  color: theme.mutedInkColor,
                ),
                onPressed: () {
                  final text = _inlineTextCtrl.text;
                  if (text.isNotEmpty) {
                    _inlineTextCtrl.text = text.substring(0, text.length - 1);
                    setState(() {});
                  } else {
                    unawaited(mgr.sendKey(RemoteKey.del));
                  }
                },
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                tooltip: widget.strings.send,
                icon: Icon(
                  _inlineTextCtrl.text.isNotEmpty
                      ? LucideIcons.sendHorizontal
                      : LucideIcons.cornerDownLeft,
                  size: 16,
                  color: theme.accentColor,
                ),
                onPressed: () => unawaited(_submitInlineText()),
              ),
            ],
          ),
        ),
        if (vol != null && vol.max > 0) ...[
          const SizedBox(height: 8),
          Text(
            vol.muted ? 'Volume: Muted' : 'Volume: ${vol.level} / ${vol.max}',
            style: AppTheme.mono(size: 11, color: theme.mutedInkColor),
          ),
        ],
        if (favorites.isNotEmpty) ...[
          SizedBox(height: compact ? 10 : 14),
          Wrap(
            spacing: compact ? 6 : 8,
            runSpacing: compact ? 6 : 8,
            alignment: WrapAlignment.center,
            children: [
              for (final app in favorites)
                GlassChip(
                  icon: LucideIcons.play,
                  label: app.label,
                  showCheckmark: false,
                  compact: compact || inner,
                  onTap: () => mgr.launchApp(app),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _PathBadgesRow extends ConsumerWidget {
  const _PathBadgesRow({
    required this.session,
    required this.device,
    this.compact = false,
  });

  final SessionState session;
  final TvDevice? device;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Color? colorOf(PathHealth h) {
      return switch (h.status) {
        TransportStatus.connected => GlassTokens.linkGreen,
        TransportStatus.connecting ||
        TransportStatus.awaitingUser =>
          GlassTokens.amberWait,
        TransportStatus.error => GlassTokens.signalLost,
        TransportStatus.disconnected => null,
      };
    }

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: device == null
                ? null
                : () async {
                    if (device!.atvPaired) {
                      await ref.read(sessionProvider.notifier).connectAtv(device!);
                    } else {
                      await showAtvPinPairingSheet(
                        context: context,
                        ref: ref,
                        device: device!,
                      );
                    }
                  },
            child: GlassBadge(
              label: 'ATV',
              active: session.atv.isConnected,
              statusColor: colorOf(session.atv),
              compact: compact,
            ),
          ),
          SizedBox(width: compact ? 5 : 8),
          GestureDetector(
            onTap: device == null
                ? null
                : () => ref.read(sessionProvider.notifier).connectAdb(device!),
            child: GlassBadge(
              label: 'ADB',
              active: session.adb.isConnected,
              statusColor: colorOf(session.adb),
              compact: compact,
            ),
          ),
          SizedBox(width: compact ? 5 : 8),
          GlassBadge(
            label: 'MIRROR',
            active: session.mirror.isConnected,
            statusColor: colorOf(session.mirror),
            compact: compact,
          ),
        ],
      ),
    );
  }
}

class _AdbAuthBanner extends StatelessWidget {
  const _AdbAuthBanner({required this.strings, required this.onRetry});

  final AppStrings strings;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    return LiquidGlass(
      shape: const GlassShape.rounded(GlassTokens.radiusInner),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const Icon(LucideIcons.shieldAlert, color: GlassTokens.amberWait, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.adbAuthTitle,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  strings.adbAuthBody,
                  style: TextStyle(fontSize: 12, color: theme.mutedInkColor),
                ),
              ],
            ),
          ),
          if (onRetry != null)
            GlassInnerButton(
              width: 78,
              height: 36,
              onPressed: onRetry,
              child: Text(strings.retry, style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}

/// Opens the TV keyboard modal (Bottom Sheet on phone or Glass Dialog on desktop)
/// supporting both Batch send, Live real-time character streaming, and special
/// TV editing keys (`Space`, `Backspace`, `Enter`, `Search`).
Future<void> showTvKeyboardModal(
  BuildContext context,
  WidgetRef ref,
  AppStrings s, {
  bool dialog = false,
}) {
  final body = _TvKeyboardPanel(strings: s);
  if (dialog) {
    return showGlassDialog<void>(context: context, builder: (_) => body);
  }
  return showGlassSheet<void>(context: context, builder: (_) => body);
}

class _TvKeyboardPanel extends ConsumerStatefulWidget {
  const _TvKeyboardPanel({required this.strings});

  final AppStrings strings;

  @override
  ConsumerState<_TvKeyboardPanel> createState() => _TvKeyboardPanelState();
}

class _TvKeyboardPanelState extends ConsumerState<_TvKeyboardPanel> {
  final TextEditingController _ctrl = TextEditingController();
  bool _liveTyping = false;
  String _prevText = '';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _onTextChanged(String next) async {
    if (!_liveTyping) {
      _prevText = next;
      return;
    }
    final mgr = ref.read(sessionProvider.notifier);
    if (next.length > _prevText.length && next.startsWith(_prevText)) {
      final delta = next.substring(_prevText.length);
      _prevText = next;
      await mgr.sendText(delta);
    } else if (next.length < _prevText.length && _prevText.startsWith(next)) {
      final deleted = _prevText.length - next.length;
      _prevText = next;
      for (var i = 0; i < deleted; i++) {
        await mgr.sendKey(RemoteKey.del);
      }
    } else {
      final oldLen = _prevText.length;
      _prevText = next;
      for (var i = 0; i < oldLen; i++) {
        await mgr.sendKey(RemoteKey.del);
      }
      if (next.isNotEmpty) {
        await mgr.sendText(next);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final theme = GlassTheme.of(context);
    final mgr = ref.read(sessionProvider.notifier);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(LucideIcons.keyboard, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                s.sendTextHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
            ),
            GlassChip(
              label: s.liveTyping,
              selected: _liveTyping,
              compact: true,
              onTap: () => setState(() {
                _liveTyping = !_liveTyping;
                _prevText = _ctrl.text;
              }),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _ctrl,
          autofocus: true,
          style: TextStyle(fontSize: 15, color: theme.inkColor),
          onChanged: (val) => unawaited(_onTextChanged(val)),
          onSubmitted: (val) async {
            if (!_liveTyping && val.isNotEmpty) {
              await mgr.sendText(val);
            } else {
              await mgr.sendKey(RemoteKey.enter);
            }
            if (context.mounted) Navigator.of(context).pop();
          },
          decoration: InputDecoration(
            hintText: s.sendTextHint,
            filled: true,
            fillColor: theme.overLight
                ? GlassTokens.innerFillLight
                : GlassTokens.innerFillDark,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: theme.hairlineColor),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            GlassChip(
              label: s.isId ? RemoteKey.space.labelId : RemoteKey.space.labelEn,
              showCheckmark: false,
              compact: true,
              onTap: () => unawaited(mgr.sendKey(RemoteKey.space)),
            ),
            GlassChip(
              icon: LucideIcons.delete,
              label: s.isId ? RemoteKey.del.labelId : RemoteKey.del.labelEn,
              showCheckmark: false,
              compact: true,
              onTap: () => unawaited(mgr.sendKey(RemoteKey.del)),
            ),
            GlassChip(
              icon: LucideIcons.cornerDownLeft,
              label: 'Enter',
              showCheckmark: false,
              compact: true,
              onTap: () => unawaited(mgr.sendKey(RemoteKey.enter)),
            ),
            GlassChip(
              icon: LucideIcons.search,
              label: s.isId ? RemoteKey.search.labelId : RemoteKey.search.labelEn,
              showCheckmark: false,
              compact: true,
              onTap: () => unawaited(mgr.sendKey(RemoteKey.search)),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: GlassInnerButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(s.cancel),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: GlassInnerButton(
                accent: true,
                onPressed: () async {
                  final text = _ctrl.text;
                  if (!_liveTyping && text.isNotEmpty) {
                    await mgr.sendText(text);
                  } else {
                    await mgr.sendKey(RemoteKey.enter);
                  }
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: Text(s.send),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

Future<void> _showNumpadSheet(
  BuildContext context,
  WidgetRef ref,
  AppStrings s,
) {
  final mgr = ref.read(sessionProvider.notifier);
  const rows = [
    [RemoteKey.num1, RemoteKey.num2, RemoteKey.num3],
    [RemoteKey.num4, RemoteKey.num5, RemoteKey.num6],
    [RemoteKey.num7, RemoteKey.num8, RemoteKey.num9],
    [RemoteKey.channelDown, RemoteKey.num0, RemoteKey.channelUp],
  ];

  return showGlassSheet<void>(
    context: context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                s.numpad,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
            ),
            GlassInnerButton(
              width: 90,
              height: 36,
              onPressed: () => mgr.sendKey(RemoteKey.inputSource),
              child: const Text('Input', style: TextStyle(fontSize: 13)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final row in rows)
          Row(
            children: [
              for (final key in row)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: GlassInnerButton(
                      height: 48,
                      onPressed: () => mgr.sendKey(key),
                      child: Text(
                        s.isId ? key.labelId : key.labelEn,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    ),
  );
}
