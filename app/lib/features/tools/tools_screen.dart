import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass/liquid_glass.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../services/session/session_manager.dart';
import '../../services/session/tv_controller.dart';

/// Power-user ADB utilities: screenshot, device props, interactive shell,
/// APK install, and disabling ADB over Wi-Fi (`FEATURES.md` §6).
class ToolsScreen extends ConsumerStatefulWidget {
  const ToolsScreen({super.key});

  @override
  ConsumerState<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends ConsumerState<ToolsScreen> {
  final TextEditingController _shellCtrl = TextEditingController();
  final List<String> _shellHistory = <String>[];
  String? _deviceProps;
  bool _busy = false;

  @override
  void dispose() {
    _shellCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final s = AppStrings(settings.localeCode);
    final session = ref.watch(sessionProvider);
    final mgr = ref.read(sessionProvider.notifier);
    final adb = mgr.adbController;
    final theme = GlassTheme.of(context);

    final compact = MediaQuery.sizeOf(context).width < 395;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.all(compact ? 14 : 20),
          children: [
            Row(
              children: [
                GlassButton(
                  icon: LucideIcons.arrowLeft,
                  circular: true,
                  size: compact ? 38 : 44,
                  onPressed: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 12),
                Text(
                  s.toolsTitle,
                  style: compact
                      ? Theme.of(context).textTheme.titleLarge
                      : Theme.of(context).textTheme.headlineMedium,
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (!session.adb.isConnected || adb == null)
              LiquidGlass(
                shape: const GlassShape.panel(),
                padding: const EdgeInsets.all(20),
                child: Text(
                  s.mirrorNeedsAdb,
                  style: TextStyle(fontSize: 14, color: theme.mutedInkColor),
                ),
              )
            else ...[
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  GlassButton(
                    icon: LucideIcons.camera,
                    label: s.takeScreenshot,
                    onPressed: _busy
                        ? null
                        : () async {
                            setState(() => _busy = true);
                            try {
                              await mgr.captureScreenshot();
                              final shot = ref.read(sessionProvider).lastScreenshot;
                              if (shot != null) {
                                final dir = await getApplicationDocumentsDirectory();
                                final file = File(
                                  '${dir.path}/tv_${DateTime.now().millisecondsSinceEpoch}.png',
                                );
                                await file.writeAsBytes(shot);
                                if (context.mounted) {
                                  GlassToast.show(
                                    context,
                                    message: 'Screenshot: ${file.path}',
                                    icon: LucideIcons.check,
                                  );
                                }
                              }
                            } catch (e) {
                              if (context.mounted) {
                                GlassToast.show(context, message: '$e');
                              }
                            } finally {
                              if (mounted) setState(() => _busy = false);
                            }
                          },
                  ),
                  GlassButton(
                    icon: LucideIcons.packagePlus,
                    label: s.installApk,
                    onPressed: _busy
                        ? null
                        : () async {
                            final picked = await FilePicker.platform.pickFiles(
                              type: FileType.custom,
                              allowedExtensions: const ['apk'],
                              withData: true,
                            );
                            final file = picked?.files.single;
                            if (file == null) return;
                            final bytes = file.bytes ??
                                (file.path != null
                                    ? await File(file.path!).readAsBytes()
                                    : null);
                            if (bytes == null) return;
                            setState(() => _busy = true);
                            try {
                              final out = await adb.connection!.installApk(bytes);
                              if (context.mounted) {
                                GlassToast.show(
                                  context,
                                  message: out.isEmpty ? 'APK installed' : out,
                                  icon: LucideIcons.check,
                                );
                              }
                            } catch (e) {
                              if (context.mounted) {
                                GlassToast.show(context, message: '$e');
                              }
                            } finally {
                              if (mounted) setState(() => _busy = false);
                            }
                          },
                  ),
                  GlassButton(
                    icon: LucideIcons.info,
                    label: 'Info Device',
                    onPressed: () async {
                      final info = await adb.readDeviceProperties();
                      if (mounted) setState(() => _deviceProps = info['raw']);
                    },
                  ),
                  GlassButton(
                    icon: LucideIcons.shieldOff,
                    label: s.disableAdbWifi,
                    onPressed: () async {
                      await adb.disableAdbOverWifi();
                      await mgr.disconnectAll();
                      if (context.mounted) {
                        GlassToast.show(context, message: 'ADB TCP disabled');
                      }
                    },
                  ),
                ],
              ),
              if (session.lastScreenshot != null) ...[
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(GlassTokens.radiusMirror),
                  child: Image.memory(session.lastScreenshot!, fit: BoxFit.contain),
                ),
              ],
              if (_deviceProps != null && _deviceProps!.isNotEmpty) ...[
                const SizedBox(height: 16),
                LiquidGlass(
                  shape: const GlassShape.panel(),
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    _deviceProps!,
                    style: AppTheme.mono(size: 12, color: theme.inkColor),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              LiquidGlass(
                shape: const GlassShape.panel(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'ADB Shell',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _shellCtrl,
                            style: AppTheme.mono(size: 13, color: theme.inkColor),
                            onSubmitted: (_) => _runShell(adb),
                            decoration: InputDecoration(
                              hintText: s.shellHint,
                              isDense: true,
                              filled: true,
                              fillColor: GlassTokens.innerFillDark,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(color: theme.hairlineColor),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GlassInnerButton(
                          width: 68,
                          height: 40,
                          accent: true,
                          onPressed: () => _runShell(adb),
                          child: const Text('Run', style: TextStyle(fontSize: 13)),
                        ),
                      ],
                    ),
                    if (_shellHistory.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: GlassTokens.livingRoomNight,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _shellHistory.join('\n'),
                          style: AppTheme.mono(
                            size: 12,
                            color: GlassTokens.glassInk,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _runShell(AdbController adb) async {
    final cmd = _shellCtrl.text.trim();
    if (cmd.isEmpty) return;
    _shellCtrl.clear();
    setState(() => _shellHistory.add('\$ $cmd'));
    try {
      final res = await adb.connection!.shell(cmd);
      final out = res.stdout.trim();
      final err = res.stderr.trim();
      setState(() {
        if (out.isNotEmpty) _shellHistory.add(out);
        if (err.isNotEmpty) _shellHistory.add('ERR: $err');
        if (_shellHistory.length > 40) {
          _shellHistory.removeRange(0, _shellHistory.length - 40);
        }
      });
    } catch (e) {
      setState(() => _shellHistory.add('ERR: $e'));
    }
  }
}
