import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass/liquid_glass.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:scrcpy_client/scrcpy_client.dart';
import 'package:scrcpy_video/scrcpy_video.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/connection_status.dart';
import '../../domain/models/remote_key.dart';
import '../../services/session/session_manager.dart';

/// Live scrcpy screen mirror view with Clear-material auto-hiding HUD,
/// direct touch/drag/scroll injection, and quality preset pills (`DESIGN.md` §7.11).
class MirrorScreen extends ConsumerStatefulWidget {
  const MirrorScreen({
    super.key,
    this.embedded = false,
    this.compact = false,
    this.onKeyboard,
  });

  final bool embedded;
  final bool compact;
  final VoidCallback? onKeyboard;

  @override
  ConsumerState<MirrorScreen> createState() => _MirrorScreenState();
}

class _MirrorScreenState extends ConsumerState<MirrorScreen> {
  bool _overlayVisible = true;
  bool _fullscreen = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _armHideTimer();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _armHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && ref.read(sessionProvider).mirror.isConnected) {
        setState(() => _overlayVisible = false);
      }
    });
  }

  void _revealOverlay() {
    if (!_overlayVisible) {
      setState(() => _overlayVisible = true);
    }
    _armHideTimer();
  }

  (int x, int y) _mapToStream(Offset local, Size widgetSize, MirrorStats stats) {
    if (widgetSize.width <= 0 ||
        widgetSize.height <= 0 ||
        stats.width <= 0 ||
        stats.height <= 0) {
      return (0, 0);
    }
    final tx = (local.dx / widgetSize.width * stats.width)
        .round()
        .clamp(0, stats.width);
    final ty = (local.dy / widgetSize.height * stats.height)
        .round()
        .clamp(0, stats.height);
    return (tx, ty);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final s = AppStrings(settings.localeCode);
    final session = ref.watch(sessionProvider);
    final mgr = ref.read(sessionProvider.notifier);
    final stats = session.mirrorStats;
    final theme = GlassTheme.of(context);

    final aspect = (stats.width > 0 && stats.height > 0)
        ? stats.width / stats.height
        : 16 / 9;

    final body = Center(
      child: AspectRatio(
        aspectRatio: aspect,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(
            _fullscreen
                ? 0
                : (widget.compact
                    ? GlassTokens.radiusInner
                    : GlassTokens.radiusMirror),
          ),
          child: DecoratedBox(
            decoration: const BoxDecoration(color: GlassTokens.livingRoomNight),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (session.mirror.isConnected)
                  LayoutBuilder(
                    builder: (context, box) {
                      final viewSize = box.biggest;
                      return Listener(
                        onPointerSignal: (signal) {
                          if (signal is PointerScrollEvent) {
                            final (tx, ty) =
                                _mapToStream(signal.localPosition, viewSize, stats);
                            unawaited(
                              mgr.sendScroll(
                                x: tx,
                                y: ty,
                                dx: -signal.scrollDelta.dx / 120.0,
                                dy: -signal.scrollDelta.dy / 120.0,
                              ),
                            );
                          }
                        },
                        onPointerDown: (e) {
                          final (tx, ty) =
                              _mapToStream(e.localPosition, viewSize, stats);
                          unawaited(
                            mgr.sendTouch(
                              action: ScrcpyInputAction.down,
                              pointerId: e.pointer,
                              x: tx,
                              y: ty,
                            ),
                          );
                        },
                        onPointerMove: (e) {
                          final (tx, ty) =
                              _mapToStream(e.localPosition, viewSize, stats);
                          unawaited(
                            mgr.sendTouch(
                              action: ScrcpyInputAction.move,
                              pointerId: e.pointer,
                              x: tx,
                              y: ty,
                            ),
                          );
                        },
                        onPointerUp: (e) {
                          final (tx, ty) =
                              _mapToStream(e.localPosition, viewSize, stats);
                          unawaited(
                            mgr.sendTouch(
                              action: ScrcpyInputAction.up,
                              pointerId: e.pointer,
                              x: tx,
                              y: ty,
                            ),
                          );
                        },
                        child: ScrcpyVideoView(controller: mgr.videoController),
                      );
                    },
                  )
                else
                  _MirrorStandbyView(
                    session: session,
                    strings: s,
                    compact: widget.compact,
                    onStart: () => mgr.startMirror(),
                    onLowerQuality: () async {
                      await ref.read(settingsProvider.notifier).update(
                            settings.copyWith(
                              preset: ScrcpyQualityPreset.saver,
                              maxSize: ScrcpyQualityPreset.saver.maxSize,
                              videoBitRate:
                                  ScrcpyQualityPreset.saver.videoBitRate,
                              maxFps: ScrcpyQualityPreset.saver.maxFps,
                            ),
                          );
                      await mgr.startMirror();
                    },
                  ),
                // Edge tap zone to bring back hidden Clear HUD overlay.
                if (session.mirror.isConnected && !_overlayVisible)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 44,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _revealOverlay,
                    ),
                  ),
                // Clear material HUD (max 4 glass elements over live video).
                if (session.mirror.isConnected)
                  IgnorePointer(
                    ignoring: !_overlayVisible,
                    child: AnimatedOpacity(
                      opacity: _overlayVisible ? 1 : 0,
                      duration: theme.reducedMotion
                          ? Duration.zero
                          : GlassTokens.overlayFadeDuration,
                      child: Padding(
                        padding: EdgeInsets.all(widget.compact ? 8 : 12),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _MirrorTopHud(
                              tvName: session.device?.name ?? 'Android TV',
                              stats: stats,
                              fullscreen: _fullscreen,
                              compact: widget.compact,
                              onKeyboard: widget.onKeyboard,
                              onTogglePower: mgr.toggleTvDisplayPower,
                              onToggleFullscreen: () {
                                _revealOverlay();
                                setState(() => _fullscreen = !_fullscreen);
                              },
                              onClose: mgr.stopMirror,
                            ),
                            if (!widget.compact)
                              _MirrorBottomHud(
                                strings: s,
                                onInteract: _revealOverlay,
                                onBack: () => mgr.sendKey(RemoteKey.back),
                                onHome: () => mgr.sendKey(RemoteKey.home),
                                onVolDown: () => mgr.sendKey(RemoteKey.volumeDown),
                                onVolUp: () => mgr.sendKey(RemoteKey.volumeUp),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (session.mirror.isConnected)
                  Positioned(
                    top: widget.compact ? 46 : 60,
                    left: 16,
                    right: 16,
                    child: IgnorePointer(
                      child: Center(
                        child: _MirrorDiagnosticBanner(
                          stats: stats,
                          serverLogs: session.serverLogs,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    if (widget.embedded) return body;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        _fullscreen ? 0 : 16,
        _fullscreen ? 0 : 16,
        _fullscreen ? 0 : 16,
        _fullscreen ? 0 : 104,
      ),
      child: Column(
        children: [
          Expanded(child: body),
          if (!session.mirror.isConnected) ...[
            const SizedBox(height: 14),
            _QualityPresetBar(strings: s),
          ],
        ],
      ),
    );
  }
}

class _MirrorTopHud extends StatelessWidget {
  const _MirrorTopHud({
    required this.tvName,
    required this.stats,
    required this.fullscreen,
    this.compact = false,
    this.onKeyboard,
    required this.onTogglePower,
    required this.onToggleFullscreen,
    required this.onClose,
  });

  final String tvName;
  final MirrorStats stats;
  final bool fullscreen;
  final bool compact;
  final VoidCallback? onKeyboard;
  final VoidCallback onTogglePower;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      material: GlassMaterial.clear,
      shape: const GlassShape.pill(),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 14,
        vertical: compact ? 5 : 8,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!compact) ...[
            Flexible(
              child: Text(
                tvName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Text(
            '${stats.fps} fps · ${stats.latencyMs} ms · ${_formatBitrate(stats.bitrateMbps)}',
            style: AppTheme.mono(
              size: compact ? 10 : 11,
              color: GlassTokens.glassInkMuted,
            ),
          ),
          if (onKeyboard != null) ...[
            const SizedBox(width: 10),
            GestureDetector(
              onTap: onKeyboard,
              child: Icon(LucideIcons.keyboard, size: compact ? 16 : 18),
            ),
          ],
          const SizedBox(width: 10),
          GestureDetector(
            onTap: onTogglePower,
            child: Icon(
              stats.displayPowerOn ? LucideIcons.monitor : LucideIcons.monitorOff,
              size: compact ? 16 : 18,
            ),
          ),
          if (!compact) ...[
            const SizedBox(width: 10),
            GestureDetector(
              onTap: onToggleFullscreen,
              child: Icon(
                fullscreen ? LucideIcons.minimize2 : LucideIcons.maximize2,
                size: 18,
              ),
            ),
          ],
          const SizedBox(width: 10),
          GestureDetector(
            onTap: onClose,
            child: Icon(LucideIcons.x, size: compact ? 16 : 18),
          ),
        ],
      ),
    );
  }
}

class _MirrorBottomHud extends StatelessWidget {
  const _MirrorBottomHud({
    required this.strings,
    required this.onInteract,
    required this.onBack,
    required this.onHome,
    required this.onVolDown,
    required this.onVolUp,
  });

  final AppStrings strings;
  final VoidCallback onInteract;
  final VoidCallback onBack;
  final VoidCallback onHome;
  final VoidCallback onVolDown;
  final VoidCallback onVolUp;

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      material: GlassMaterial.clear,
      shape: const GlassShape.pill(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: () {
              onInteract();
              onBack();
            },
            child: const Icon(LucideIcons.undo2, size: 20),
          ),
          const SizedBox(width: 20),
          GestureDetector(
            onTap: () {
              onInteract();
              onHome();
            },
            child: const Icon(LucideIcons.house, size: 20),
          ),
          const SizedBox(width: 20),
          GestureDetector(
            onTap: () {
              onInteract();
              onVolDown();
            },
            child: const Icon(LucideIcons.volume1, size: 20),
          ),
          const SizedBox(width: 14),
          GestureDetector(
            onTap: () {
              onInteract();
              onVolUp();
            },
            child: const Icon(LucideIcons.volume2, size: 20),
          ),
        ],
      ),
    );
  }
}

class _MirrorStandbyView extends StatelessWidget {
  const _MirrorStandbyView({
    required this.session,
    required this.strings,
    this.compact = false,
    required this.onStart,
    required this.onLowerQuality,
  });

  final SessionState session;
  final AppStrings strings;
  final bool compact;
  final VoidCallback onStart;
  final VoidCallback onLowerQuality;

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    final isBusy = session.mirror.isBusy;
    final hasError = session.mirror.status == TransportStatus.error;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(compact ? 14 : 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              hasError ? LucideIcons.circleAlert : LucideIcons.cast,
              size: compact ? 26 : 36,
              color: hasError ? GlassTokens.signalLost : theme.inkColor,
            ),
            SizedBox(height: compact ? 8 : 14),
            if (isBusy)
              Text(
                'Menyiapkan scrcpy… ${session.mirrorStats.stage}',
                style: AppTheme.mono(size: compact ? 12 : 13, color: theme.inkColor),
                textAlign: TextAlign.center,
              )
            else if (hasError) ...[
              Text(
                session.mirror.message ?? 'scrcpy error',
                style: TextStyle(
                  fontSize: compact ? 12 : 13,
                  color: GlassTokens.signalLost,
                ),
                textAlign: TextAlign.center,
                maxLines: compact ? 2 : 3,
                overflow: TextOverflow.ellipsis,
              ),
              SizedBox(height: compact ? 10 : 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  GlassButton(
                    accent: true,
                    label: strings.retry,
                    onPressed: onStart,
                  ),
                  GlassButton(
                    label: strings.qualitySaver,
                    onPressed: onLowerQuality,
                  ),
                ],
              ),
            ] else if (!session.adb.isConnected) ...[
              Text(
                strings.mirrorNeedsAdb,
                style: TextStyle(
                  fontSize: compact ? 12 : 14,
                  color: theme.mutedInkColor,
                ),
                textAlign: TextAlign.center,
              ),
            ] else ...[
              GlassButton(
                accent: true,
                icon: LucideIcons.play,
                label: strings.startMirror,
                onPressed: onStart,
              ),
            ],
            if (session.serverLogs.isNotEmpty) ...[
              SizedBox(height: compact ? 8 : 14),
              Text(
                session.serverLogs.last,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.mono(size: 11, color: theme.mutedInkColor),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _formatBitrate(double mbps) {
  if (mbps > 0 && mbps < 0.1) {
    return '${(mbps * 1000).round()} kbps';
  }
  return '${mbps.toStringAsFixed(1)} Mbps';
}

class _MirrorDiagnosticBanner extends StatelessWidget {
  const _MirrorDiagnosticBanner({
    required this.stats,
    required this.serverLogs,
  });

  final MirrorStats stats;
  final List<String> serverLogs;

  @override
  Widget build(BuildContext context) {
    String? notice;
    if (stats.decoderError != null && stats.decodedFrames == 0) {
      notice = 'Decoder error: ${stats.decoderError}';
    } else if (stats.fps > 0 && stats.decodedFrames == 0) {
      notice =
          'Menunggu keyframe IDR (paket: ${stats.fps} fps, err: ${stats.sendErrors})';
    } else if (stats.nonBlack == false) {
      notice =
          'Decoder aktif (${stats.decodedFrames}f, ${stats.width}x${stats.height}) · TV mengirim frame hitam/DRM';
    }
    if (notice == null) return const SizedBox.shrink();

    final lastLog = serverLogs.isNotEmpty ? serverLogs.last.trim() : '';
    final text = lastLog.isNotEmpty ? '$notice · $lastLog' : notice;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: LiquidGlass(
        material: GlassMaterial.clear,
        shape: const GlassShape.pill(),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.mono(size: 10, color: GlassTokens.amberWait),
        ),
      ),
    );
  }
}

class _QualityPresetBar extends ConsumerWidget {
  const _QualityPresetBar({required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    Future<void> select(ScrcpyQualityPreset preset) {
      return ref.read(settingsProvider.notifier).update(
            settings.copyWith(
              preset: preset,
              maxSize: preset.maxSize,
              videoBitRate: preset.videoBitRate,
              maxFps: preset.maxFps,
            ),
          );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: [
        GlassChip(
          label: strings.qualitySaver,
          selected: settings.preset == ScrcpyQualityPreset.saver,
          onTap: () => select(ScrcpyQualityPreset.saver),
        ),
        GlassChip(
          label: strings.qualityBalanced,
          selected: settings.preset == ScrcpyQualityPreset.balanced,
          onTap: () => select(ScrcpyQualityPreset.balanced),
        ),
        GlassChip(
          label: strings.qualitySharp,
          selected: settings.preset == ScrcpyQualityPreset.sharp,
          onTap: () => select(ScrcpyQualityPreset.sharp),
        ),
      ],
    );
  }
}
