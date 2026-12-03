import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass/liquid_glass.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/tv_device.dart';
import '../../services/session/session_manager.dart';
import '../pairing/pairing_sheets.dart';

/// Device discovery & saved TV management screen (`DESIGN.md` §7.12, §7.13).
class DevicesScreen extends ConsumerStatefulWidget {
  const DevicesScreen({super.key, this.onConnected});

  final VoidCallback? onConnected;

  @override
  ConsumerState<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends ConsumerState<DevicesScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(discoveryServiceProvider).startMdnsScan(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final s = AppStrings(settings.localeCode);
    final saved = ref.watch(devicesProvider);
    final discoverySvc = ref.watch(discoveryServiceProvider);
    final discoveredAsync = ref.watch(discoveredTvsProvider);
    final discovered = discoveredAsync.valueOrNull ?? discoverySvc.currentResults;
    final session = ref.watch(sessionProvider);
    final theme = GlassTheme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 395;
        final padH = compact ? 12.0 : 20.0;

        return ListView(
          padding: EdgeInsets.fromLTRB(padH, 18, padH, compact ? 24 : 120),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.tabDevices,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: compact
                        ? Theme.of(context).textTheme.titleLarge
                        : Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                GlassButton(
                  icon: LucideIcons.helpCircle,
                  circular: true,
                  size: 40,
                  semanticLabel: s.onboardingAdb,
                  onPressed: () => showAdbOnboardingDialog(context, s),
                ),
                const SizedBox(width: 8),
                if (compact)
                  GlassButton(
                    icon: LucideIcons.plus,
                    circular: true,
                    size: 40,
                    semanticLabel: s.addIp,
                    onPressed: () => _showAddManualDialog(context, s),
                  )
                else
                  GlassButton(
                    icon: LucideIcons.plus,
                    label: s.addIp,
                    onPressed: () => _showAddManualDialog(context, s),
                  ),
              ],
            ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: GlassChip(
                icon: LucideIcons.radar,
                label: discoverySvc.isScanning ? s.scanning : s.scanNetwork,
                selected: discoverySvc.isScanning,
                showCheckmark: false,
                compact: compact,
                onTap: () => ref.read(discoveryServiceProvider).startMdnsScan(),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: GlassChip(
                icon: LucideIcons.network,
                label: s.subnetScan,
                showCheckmark: false,
                compact: compact,
                onTap: () => ref.read(discoveryServiceProvider).runSubnetFallbackScan(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        if (saved.isNotEmpty) ...[
          Text(
            s.savedHeading,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: theme.mutedInkColor,
            ),
          ),
          const SizedBox(height: 8),
          GlassListGroup(
            style: GlassListStyle.separated,
            items: [
              for (final device in saved)
                _buildSavedCard(context, device, session, s, theme, compact),
            ],
          ),
          const SizedBox(height: 24),
        ],
        if (discovered.isNotEmpty) ...[
          Text(
            s.discoveredHeading,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: theme.mutedInkColor,
            ),
          ),
          const SizedBox(height: 8),
          GlassListGroup(
            style: GlassListStyle.separated,
            items: [
              for (final tv in discovered)
                GlassListItem(
                  compact: compact,
                  leading: Icon(LucideIcons.tv, size: compact ? 18 : 22),
                  headline: tv.name,
                  supportingText: tv.host,
                  badges: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (tv.supportsAtv) ...[
                          GlassBadge(label: 'ATV', active: true, compact: compact),
                          if (tv.supportsAdb) const SizedBox(width: 4),
                        ],
                        if (tv.supportsAdb)
                          GlassBadge(label: 'ADB', active: true, compact: compact),
                      ],
                    ),
                  ),
                  trailing: GlassInnerButton(
                    width: compact ? 80 : 96,
                    height: compact ? 32 : 36,
                    accent: true,
                    onPressed: () => _connectDiscovered(tv, s),
                    child: Text(
                      s.connect,
                      style: TextStyle(fontSize: compact ? 11 : 12),
                    ),
                  ),
                ),
            ],
          ),
        ] else if (discoverySvc.isScanning && saved.isEmpty) ...[
          // Skeleton loading state (`DESIGN.md` §7.13, no circular spinner).
          _SkeletonDeviceList(theme: theme),
        ] else if (saved.isEmpty) ...[
          _EmptyDevicesState(
            strings: s,
            compact: compact,
            onScan: () => ref.read(discoveryServiceProvider).startMdnsScan(),
            onAddIp: () => _showAddManualDialog(context, s),
          ),
        ],
      ],
    );
      },
    );
  }

  Widget _buildSavedCard(
    BuildContext context,
    TvDevice device,
    SessionState session,
    AppStrings s,
    GlassThemeData theme,
    bool compact,
  ) {
    final isCurrent = session.device?.id == device.id;
    final atvOn = isCurrent && session.atv.isConnected;
    final adbOn = isCurrent && session.adb.isConnected;
    final mirrorOn = isCurrent && session.mirror.isConnected;
    final dotColor = (atvOn || adbOn)
        ? GlassTokens.linkGreen
        : (isCurrent && (session.atv.isBusy || session.adb.isBusy))
            ? GlassTokens.amberWait
            : theme.mutedInkColor;

    return GlassListItem(
      compact: compact,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: compact ? 7 : 8,
            height: compact ? 7 : 8,
            decoration: BoxDecoration(shape: BoxShape.circle, color: dotColor),
          ),
          SizedBox(width: compact ? 6 : 10),
          Icon(LucideIcons.tv, size: compact ? 18 : 22),
        ],
      ),
      headline: device.name,
      supportingText: '${device.host}:${device.adbPort}',
      badges: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassBadge(
              label: 'ATV',
              active: atvOn || device.atvPaired,
              compact: compact,
            ),
            SizedBox(width: compact ? 4 : 6),
            GlassBadge(
              label: 'ADB',
              active: adbOn || device.adbAuthorized,
              compact: compact,
            ),
            SizedBox(width: compact ? 4 : 6),
            GlassBadge(label: 'MIRROR', active: mirrorOn, compact: compact),
          ],
        ),
      ),
      trailing: PopupMenuButton<String>(
        padding: EdgeInsets.zero,
        constraints: compact
            ? const BoxConstraints(minWidth: 28, minHeight: 28)
            : null,
        icon: Icon(LucideIcons.ellipsisVertical, color: theme.inkColor, size: 18),
        onSelected: (action) async {
          if (action == 'pair_atv') {
            await showAtvPinPairingSheet(
              context: context,
              ref: ref,
              device: device,
            );
          } else if (action == 'connect') {
            await ref.read(sessionProvider.notifier).selectAndConnect(device);
            widget.onConnected?.call();
          } else if (action == 'disconnect') {
            await ref.read(sessionProvider.notifier).disconnectAll();
          } else if (action == 'rename') {
            await _showRenameDialog(device, s);
          } else if (action == 'forget') {
            await ref.read(devicesProvider.notifier).remove(device.id);
          }
        },
        itemBuilder: (ctx) => [
          PopupMenuItem(value: 'connect', child: Text(s.connect)),
          const PopupMenuItem(value: 'pair_atv', child: Text('Pairing PIN (ATV)')),
          if (isCurrent) PopupMenuItem(value: 'disconnect', child: Text(s.disconnect)),
          PopupMenuItem(value: 'rename', child: Text(s.rename)),
          PopupMenuItem(value: 'forget', child: Text(s.forget)),
        ],
      ),
      onTap: () async {
        await ref.read(sessionProvider.notifier).selectAndConnect(device);
        widget.onConnected?.call();
      },
    );
  }

  Future<void> _connectDiscovered(DiscoveredTv tv, AppStrings s) async {
    final device = TvDevice(
      id: tv.host,
      name: tv.name,
      host: tv.host,
      atvPort: tv.atvPort ?? 6466,
      adbPort: tv.adbPort ?? 5555,
    );
    await ref.read(devicesProvider.notifier).upsert(device);
    if (tv.supportsAtv && mounted) {
      await showAtvPinPairingSheet(context: context, ref: ref, device: device);
    }
    await ref.read(sessionProvider.notifier).selectAndConnect(device);
    widget.onConnected?.call();
  }

  Future<void> _showAddManualDialog(BuildContext context, AppStrings s) async {
    final nameCtrl = TextEditingController(text: 'Living Room TV');
    final hostCtrl = TextEditingController();
    final adbPortCtrl = TextEditingController(text: '5555');
    final atvPortCtrl = TextEditingController(text: '6466');
    var pairAtv = true;

    await showGlassDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = GlassTheme.of(ctx);
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  s.addIp,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 16),
                _LabeledInput(label: 'Nama TV', controller: nameCtrl),
                const SizedBox(height: 10),
                _LabeledInput(
                  label: 'IP Address',
                  controller: hostCtrl,
                  hint: '192.168.1.20',
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _LabeledInput(label: 'Port ADB', controller: adbPortCtrl),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _LabeledInput(label: 'Port ATV', controller: atvPortCtrl),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Pairing PIN ATV sekarang',
                        style: TextStyle(fontSize: 13, color: theme.inkColor),
                      ),
                    ),
                    GlassSwitch(
                      value: pairAtv,
                      onChanged: (v) => setDialogState(() => pairAtv = v),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: GlassInnerButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: Text(s.cancel),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GlassInnerButton(
                        accent: true,
                        onPressed: () async {
                          final ip = hostCtrl.text.trim();
                          if (ip.isEmpty) return;
                          final device = TvDevice(
                            id: ip,
                            name: nameCtrl.text.trim().isEmpty
                                ? ip
                                : nameCtrl.text.trim(),
                            host: ip,
                            adbPort: int.tryParse(adbPortCtrl.text.trim()) ?? 5555,
                            atvPort: int.tryParse(atvPortCtrl.text.trim()) ?? 6466,
                          );
                          await ref.read(devicesProvider.notifier).upsert(device);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (pairAtv && context.mounted) {
                            await showAtvPinPairingSheet(
                              context: context,
                              ref: ref,
                              device: device,
                            );
                          }
                          await ref
                              .read(sessionProvider.notifier)
                              .selectAndConnect(device);
                          widget.onConnected?.call();
                        },
                        child: Text(s.connect),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showRenameDialog(TvDevice device, AppStrings s) async {
    final ctrl = TextEditingController(text: device.name);
    await showGlassDialog<void>(
      context: context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s.rename,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 14),
          _LabeledInput(label: 'Nama TV', controller: ctrl),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: GlassInnerButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(s.cancel),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GlassInnerButton(
                  accent: true,
                  onPressed: () async {
                    final nextName = ctrl.text.trim();
                    if (nextName.isNotEmpty) {
                      await ref
                          .read(devicesProvider.notifier)
                          .upsert(device.copyWith(name: nextName));
                    }
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: Text(s.save),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LabeledInput extends StatelessWidget {
  const _LabeledInput({
    required this.label,
    required this.controller,
    this.hint,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: theme.mutedInkColor),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: controller,
          style: AppTheme.mono(size: 14, color: theme.inkColor),
          decoration: InputDecoration(
            hintText: hint,
            isDense: true,
            filled: true,
            fillColor: theme.overLight
                ? GlassTokens.innerFillLight
                : GlassTokens.innerFillDark,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: theme.hairlineColor),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: GlassTokens.signalBlue, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}

class _SkeletonDeviceList extends StatefulWidget {
  const _SkeletonDeviceList({required this.theme});

  final GlassThemeData theme;

  @override
  State<_SkeletonDeviceList> createState() => _SkeletonDeviceListState();
}

class _SkeletonDeviceListState extends State<_SkeletonDeviceList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final alpha = 0.08 + 0.08 * _ctrl.value;
        return Column(
          children: [
            for (var i = 0; i < 3; i++) ...[
              Container(
                height: 82,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(GlassTokens.radiusInner),
                  color: widget.theme.inkColor.withValues(alpha: alpha),
                  border: Border.all(
                    color: widget.theme.hairlineColor.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.theme.inkColor.withValues(alpha: 0.14),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 140,
                            height: 14,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              color: widget.theme.inkColor.withValues(alpha: 0.16),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            width: 96,
                            height: 10,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(5),
                              color: widget.theme.inkColor.withValues(alpha: 0.10),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        );
      },
    );
  }
}

class _EmptyDevicesState extends StatelessWidget {
  const _EmptyDevicesState({
    required this.strings,
    required this.compact,
    required this.onScan,
    required this.onAddIp,
  });

  final AppStrings strings;
  final bool compact;
  final VoidCallback onScan;
  final VoidCallback onAddIp;

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    return LiquidGlass(
      shape: const GlassShape.panel(),
      padding: EdgeInsets.all(compact ? 16 : 28),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(LucideIcons.tv, size: 42, color: theme.inkColor),
              const SizedBox(width: 12),
              const Icon(LucideIcons.wifi, size: 28, color: GlassTokens.signalBlue),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            strings.noTvTitle,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            strings.noTvBody,
            style: TextStyle(fontSize: 14, color: theme.mutedInkColor),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              GlassButton(
                accent: true,
                icon: LucideIcons.radar,
                label: strings.scanNetwork,
                onPressed: onScan,
              ),
              GlassButton(
                icon: LucideIcons.plus,
                label: strings.addIp,
                onPressed: onAddIp,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
