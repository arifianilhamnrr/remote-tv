import 'dart:async';
import 'dart:math' as math;

import 'package:atv_remote/atv_remote.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass/liquid_glass.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/tv_device.dart';
import '../../services/session/session_manager.dart';

/// Interactive 6-hex-character PIN pairing sheet for Android TV Remote v2
/// (`DESIGN.md` §7.8: Geist Mono 32, custom hex keypad, local checksum shake).
Future<bool> showAtvPinPairingSheet({
  required BuildContext context,
  required WidgetRef ref,
  required TvDevice device,
}) async {
  final settings = ref.read(settingsProvider);
  final s = AppStrings(settings.localeCode);

  AtvPairingClient? pairing;
  String? serverName;
  try {
    (pairing, serverName) =
        await ref.read(sessionProvider.notifier).beginAtvPairing(device);
  } catch (e) {
    if (context.mounted) {
      GlassToast.show(
        context,
        message: '$e',
        icon: LucideIcons.circleAlert,
      );
    }
    return false;
  }

  if (!context.mounted) {
    await pairing.close();
    return false;
  }

  final ok = await showGlassSheet<bool>(
    context: context,
    builder: (ctx) => _PinEntryBody(
      strings: s,
      tvName: serverName ?? device.name,
      onSubmit: (pin) async {
        await ref
            .read(sessionProvider.notifier)
            .finishAtvPairing(device, pairing!, pin);
      },
    ),
  );

  if (ok != true) {
    await pairing.close();
  }
  return ok == true;
}

class _PinEntryBody extends StatefulWidget {
  const _PinEntryBody({
    required this.strings,
    required this.tvName,
    required this.onSubmit,
  });

  final AppStrings strings;
  final String tvName;
  final Future<void> Function(String pinHex) onSubmit;

  @override
  State<_PinEntryBody> createState() => _PinEntryBodyState();
}

class _PinEntryBodyState extends State<_PinEntryBody>
    with SingleTickerProviderStateMixin {
  String _pin = '';
  String? _error;
  bool _busy = false;
  late final AnimationController _shakeCtrl;

  @override
  void initState() {
    super.initState();
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
  }

  @override
  void dispose() {
    _shakeCtrl.dispose();
    super.dispose();
  }

  void _append(String ch) {
    if (_busy || _pin.length >= 6) return;
    setState(() {
      _pin += ch;
      _error = null;
    });
    if (_pin.length == 6) {
      unawaited(_submit());
    }
  }

  void _backspace() {
    if (_busy || _pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSubmit(_pin);
      if (mounted) Navigator.of(context).pop(true);
    } on AtvPairingPinMismatchException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = widget.strings.pinMismatch;
      });
      await _shakeCtrl.forward(from: 0);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$e';
      });
      await _shakeCtrl.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    const hexRows = [
      ['1', '2', '3', 'A'],
      ['4', '5', '6', 'B'],
      ['7', '8', '9', 'C'],
      ['D', '0', 'E', 'F'],
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.strings.pinTitle,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          '${widget.tvName} · ${widget.strings.pinSubtitle}',
          style: TextStyle(fontSize: 13, color: theme.mutedInkColor),
        ),
        const SizedBox(height: 20),
        AnimatedBuilder(
          animation: _shakeCtrl,
          builder: (context, child) {
            final dx = math.sin(_shakeCtrl.value * math.pi * 6) * 8 * (1 - _shakeCtrl.value);
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < 6; i++)
                Container(
                  width: 46,
                  height: 58,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: theme.overLight
                        ? GlassTokens.innerFillLight
                        : GlassTokens.innerFillDark,
                    border: Border.all(
                      color: _error != null
                          ? GlassTokens.signalLost
                          : (i == _pin.length
                              ? GlassTokens.signalBlue
                              : theme.hairlineColor.withValues(alpha: 0.4)),
                      width: i == _pin.length ? 1.5 : 1,
                    ),
                  ),
                  child: Text(
                    i < _pin.length ? _pin[i] : '',
                    style: AppTheme.mono(size: 28, color: theme.inkColor),
                  ),
                ),
            ],
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(
            _error!,
            style: const TextStyle(fontSize: 13, color: GlassTokens.signalLost),
          ),
        ],
        const SizedBox(height: 18),
        for (final row in hexRows) ...[
          Row(
            children: [
              for (final ch in row)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: GlassInnerButton(
                      height: 46,
                      onPressed: _busy ? null : () => _append(ch),
                      child: Text(
                        ch,
                        style: AppTheme.mono(size: 16, color: theme.inkColor),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: GlassInnerButton(
                height: 44,
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(widget.strings.cancel),
              ),
            ),
            const SizedBox(width: 8),
            GlassInnerButton(
              width: 72,
              height: 44,
              onPressed: _busy ? null : _backspace,
              semanticLabel: 'Backspace',
              child: const Icon(LucideIcons.delete, size: 20),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: GlassInnerButton(
                height: 44,
                accent: true,
                onPressed: _busy || _pin.length != 6 ? null : _submit,
                child: Text(widget.strings.connect),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Modal explaining how to enable Developer Options & ADB over Wi-Fi on TV.
Future<void> showAdbOnboardingDialog(BuildContext context, AppStrings s) {
  return showGlassDialog<void>(
    context: context,
    builder: (ctx) {
      final theme = GlassTheme.of(ctx);
      final steps = s.isId
          ? const [
              '1. Buka Setelan (Settings) di Android TV → Sistem → Tentang.',
              '2. Tekan "Build" / "Versi OS Android TV" sebanyak 7× hingga muncul pesan Developer.',
              '3. Kembali ke Sistem → Opsi Developer.',
              '4. Aktifkan "USB Debugging" dan/atau "Network Debugging".',
              '5. Saat menghubungkan pertama kali, pilih "Selalu izinkan" di layar TV.',
            ]
          : const [
              '1. Open Settings on Android TV → System → About.',
              '2. Click "Android TV OS build" 7 times until Developer Options unlocks.',
              '3. Return to System → Developer Options.',
              '4. Enable "USB Debugging" and/or "Network Debugging".',
              '5. When connecting, check "Always allow" and confirm OK on your TV.',
            ];
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.tv, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  s.onboardingAdb,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (final step in steps) ...[
            Text(
              step,
              style: TextStyle(fontSize: 14, color: theme.inkColor, height: 1.45),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 12),
          GlassInnerButton(
            accent: true,
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      );
    },
  );
}
