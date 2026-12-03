import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass/liquid_glass.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:scrcpy_client/scrcpy_client.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../services/input/keyboard_shortcut_mapper.dart';
import '../../services/session/session_manager.dart';
import '../apps/apps_screen.dart';
import '../devices/devices_screen.dart';
import '../mirror/mirror_screen.dart';
import '../remote/ambient_backdrop.dart';
import '../remote/remote_screen.dart';
import '../settings/settings_screen.dart';
import '../tools/tools_screen.dart';

/// Adaptive root shell implementing Phone bottom `GlassTabBar`, Tablet stacked
/// view, and Desktop split view (`DESIGN.md` §8.1–8.3) with keyboard shortcuts.
class AdaptiveHomeShell extends ConsumerStatefulWidget {
  const AdaptiveHomeShell({super.key});

  @override
  ConsumerState<AdaptiveHomeShell> createState() => _AdaptiveHomeShellState();
}

class _AdaptiveHomeShellState extends ConsumerState<AdaptiveHomeShell> {
  int _mobileTab = 0;
  bool _showDesktopSidebar = true;
  final FocusNode _keyboardFocus = FocusNode(debugLabel: 'RemoteKeyboard');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_tryAutoReconnectLastTv());
    });
  }

  Future<void> _tryAutoReconnectLastTv() async {
    final settings = ref.read(settingsProvider);
    if (!settings.autoReconnect || settings.lastDeviceId == null) return;
    final devices = ref.read(devicesProvider);
    for (final d in devices) {
      if (d.id == settings.lastDeviceId) {
        await ref.read(sessionProvider.notifier).selectAndConnect(d);
        break;
      }
    }
  }

  @override
  void dispose() {
    _keyboardFocus.dispose();
    super.dispose();
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    // Never intercept keys while the user is typing inside any TextField.
    final primaryCtx = FocusManager.instance.primaryFocus?.context;
    if (primaryCtx != null &&
        (primaryCtx.widget is EditableText ||
            primaryCtx.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return KeyEventResult.ignored;
    }

    // Ctrl+K / Cmd+K opens keyboard input dialog on desktop/tablet.
    final kb = HardwareKeyboard.instance;
    if (event.logicalKey == LogicalKeyboardKey.keyK &&
        (kb.isControlPressed || kb.isMetaPressed)) {
      final s = AppStrings(ref.read(settingsProvider).localeCode);
      unawaited(showTvKeyboardModal(context, ref, s, dialog: true));
      return KeyEventResult.handled;
    }

    final mapped = KeyboardShortcutMapper.mapLogicalKey(event.logicalKey);
    if (mapped != null) {
      unawaited(ref.read(sessionProvider.notifier).sendKey(mapped));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _openApps() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const AmbientBackdrop(child: AppsScreen()),
      ),
    );
  }

  void _openTools() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const AmbientBackdrop(child: ToolsScreen()),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const AmbientBackdrop(child: SettingsScreen()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final s = AppStrings(settings.localeCode);
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final height = size.height;

    return Focus(
      focusNode: _keyboardFocus,
      autofocus: width >= 680,
      onKeyEvent: _onKeyEvent,
      child: Scaffold(
        body: BackdropGroup(
          child: AmbientBackdrop(
            child: SafeArea(
              child: width >= 680
                  ? _buildWideLayout(s, width, height)
                  : _buildPhoneTabs(s, width),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhoneTabs(AppStrings s, double width) {
    final compactNav = width < 395;
    final screens = [
      RemoteScreen(
        onOpenDevices: () => setState(() => _mobileTab = 3),
        onOpenSettings: _openSettings,
        onOpenTools: _openTools,
      ),
      MirrorScreen(
        onKeyboard: () => showTvKeyboardModal(context, ref, s),
      ),
      const AppsScreen(),
      DevicesScreen(
        onConnected: () => setState(() => _mobileTab = 0),
      ),
    ];

    return Stack(
      children: [
        IndexedStack(index: _mobileTab, children: screens),
        Positioned(
          left: compactNav ? 12 : 16,
          right: compactNav ? 12 : 16,
          bottom: compactNav ? 10 : 14,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: GlassTabBar(
                selectedIndex: _mobileTab,
                onSelected: (i) => setState(() => _mobileTab = i),
                items: [
                  GlassTabItem(icon: LucideIcons.gamepad2, label: s.tabRemote),
                  GlassTabItem(icon: LucideIcons.cast, label: s.tabMirror),
                  GlassTabItem(icon: LucideIcons.layoutGrid, label: s.tabApps),
                  GlassTabItem(icon: LucideIcons.tv, label: s.tabDevices),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWideLayout(AppStrings s, double width, double height) {
    final session = ref.watch(sessionProvider);
    final settings = ref.watch(settingsProvider);
    final theme = GlassTheme.of(context);
    final inlineThreeColumn = width >= 1000;
    final sidebarWidth = width >= 1200 ? 316.0 : (inlineThreeColumn ? 276.0 : 304.0);
    final remoteWidth = width >= 1200 ? 316.0 : (width >= 900 ? 276.0 : 256.0);
    final outerPad = width >= 1000 ? 20.0 : 12.0;
    final colGap = width >= 1000 ? 16.0 : 12.0;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(outerPad, 12, outerPad, 8),
          child: LiquidGlass(
            material: GlassMaterial.clear,
            shape: const GlassShape.pill(),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () =>
                      setState(() => _showDesktopSidebar = !_showDesktopSidebar),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(LucideIcons.panelLeft, size: 19),
                      if (!inlineThreeColumn || width >= 760) ...[
                        const SizedBox(width: 6),
                        Text(
                          s.tabDevices,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: session.hasAnyRemote
                        ? GlassTokens.linkGreen
                        : theme.mutedInkColor,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _showDesktopSidebar = true),
                    child: Text(
                      session.device != null
                          ? '${session.device!.name} · ${session.device!.host}'
                          : s.noActiveTv,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                if (session.mirror.isConnected && width >= 820) ...[
                  Text(
                    '${session.mirrorStats.fps} fps · ${session.mirrorStats.latencyMs} ms',
                    style: AppTheme.mono(size: 12, color: theme.mutedInkColor),
                  ),
                  const SizedBox(width: 14),
                ],
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showTvKeyboardModal(context, ref, s, dialog: true),
                  child: const Icon(LucideIcons.keyboard, size: 19),
                ),
                const SizedBox(width: 14),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _openApps,
                  child: const Icon(LucideIcons.layoutGrid, size: 19),
                ),
                const SizedBox(width: 14),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _openTools,
                  child: const Icon(LucideIcons.wrench, size: 19),
                ),
                const SizedBox(width: 14),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _openSettings,
                  child: const Icon(LucideIcons.settings, size: 19),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(outerPad, 4, outerPad, 12),
            child: Stack(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (inlineThreeColumn && _showDesktopSidebar) ...[
                      SizedBox(
                        width: sidebarWidth,
                        child: LiquidGlass(
                          shape: const GlassShape.panel(),
                          child: DevicesScreen(onConnected: () {}),
                        ),
                      ),
                      SizedBox(width: colGap),
                    ],
                    Expanded(
                      child: MirrorScreen(
                        embedded: true,
                        onKeyboard: () =>
                            showTvKeyboardModal(context, ref, s, dialog: true),
                      ),
                    ),
                    SizedBox(width: colGap),
                    SizedBox(
                      width: remoteWidth,
                      child: LiquidGlass(
                        shape: const GlassShape.panel(),
                        padding: EdgeInsets.all(remoteWidth < 280 ? 12 : 16),
                        child: SingleChildScrollView(
                          child: Column(
                            children: [
                              RemoteControlPad(
                                strings: s,
                                haptic: settings.hapticFeedback,
                                dpadSize: remoteWidth < 280
                                    ? 192
                                    : (height < 700 ? 204 : 244),
                                innerPanelMode: true,
                                compact: remoteWidth < 280,
                                onOpenKeyboard: () => showTvKeyboardModal(
                                  context,
                                  ref,
                                  s,
                                  dialog: true,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                alignment: WrapAlignment.center,
                                children: [
                                  for (final preset in ScrcpyQualityPreset.values)
                                    GlassChip(
                                      label: switch (preset) {
                                        ScrcpyQualityPreset.saver => s.qualitySaver,
                                        ScrcpyQualityPreset.balanced =>
                                          s.qualityBalanced,
                                        ScrcpyQualityPreset.sharp => s.qualitySharp,
                                      },
                                      selected: settings.preset == preset,
                                      compact: remoteWidth < 280,
                                      onTap: () => ref
                                          .read(settingsProvider.notifier)
                                          .update(
                                            settings.copyWith(
                                              preset: preset,
                                              maxSize: preset.maxSize,
                                              videoBitRate: preset.videoBitRate,
                                              maxFps: preset.maxFps,
                                            ),
                                          ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                // On tablet widths (680..999), Devices/Pairing sidebar slides in as
                // a crisp overlay drawer when toggled so pairing & scanning are always accessible.
                if (!inlineThreeColumn && _showDesktopSidebar)
                  Positioned.fill(
                    child: Stack(
                      children: [
                        GestureDetector(
                          onTap: () =>
                              setState(() => _showDesktopSidebar = false),
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.32),
                          ),
                        ),
                        Positioned(
                          top: 0,
                          bottom: 0,
                          left: 0,
                          width: sidebarWidth,
                          child: LiquidGlass(
                            shape: const GlassShape.panel(),
                            child: DevicesScreen(
                              onConnected: () =>
                                  setState(() => _showDesktopSidebar = false),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
