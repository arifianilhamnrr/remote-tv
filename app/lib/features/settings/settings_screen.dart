import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass/liquid_glass.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:scrcpy_client/scrcpy_client.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../services/session/session_manager.dart';

/// Application settings: mirror quality, Liquid Glass tier, theme, language.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final s = AppStrings(settings.localeCode);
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
                  s.settingsTitle,
                  style: compact
                      ? Theme.of(context).textTheme.titleLarge
                      : Theme.of(context).textTheme.headlineMedium,
                ),
              ],
            ),
            const SizedBox(height: 20),
            GlassListGroup(
              style: GlassListStyle.merged,
              items: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Kualitas Mirror (scrcpy)',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final preset in ScrcpyQualityPreset.values)
                            GlassChip(
                              label: switch (preset) {
                                ScrcpyQualityPreset.saver => s.qualitySaver,
                                ScrcpyQualityPreset.balanced => s.qualityBalanced,
                                ScrcpyQualityPreset.sharp => s.qualitySharp,
                              },
                              selected: settings.preset == preset,
                              onTap: () => notifier.update(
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
                      const SizedBox(height: 14),
                      Text(
                        'Bitrate: ${(settings.videoBitRate / 1000000).toStringAsFixed(1)} Mbps · Max ${settings.maxSize}p · ${settings.maxFps} fps',
                        style: AppTheme.mono(size: 12, color: theme.mutedInkColor),
                      ),
                      GlassSlider(
                        value: settings.videoBitRate / 1000000.0,
                        min: 2,
                        max: 16,
                        onChanged: (mbps) => notifier.update(
                          settings.copyWith(
                            videoBitRate: (mbps.round() * 1000000),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Liquid Glass Render Tier',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final tier in GlassRenderTier.values)
                            GlassChip(
                              label: tier.name.toUpperCase(),
                              selected: settings.glassTier == tier,
                              onTap: () => notifier.update(
                                settings.copyWith(glassTier: tier),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                GlassListItem(
                  headline: s.isId ? 'Tema Gelap' : 'Dark Theme',
                  trailing: GlassSwitch(
                    value: settings.themeMode == ThemeMode.dark,
                    onChanged: (dark) => notifier.update(
                      settings.copyWith(
                        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
                      ),
                    ),
                  ),
                ),
                GlassListItem(
                  headline: s.isId ? 'Bahasa (ID / EN)' : 'Language (ID / EN)',
                  supportingText: settings.localeCode.toUpperCase(),
                  trailing: GlassInnerButton(
                    width: 68,
                    height: 34,
                    onPressed: () => notifier.update(
                      settings.copyWith(
                        localeCode: settings.localeCode == 'id' ? 'en' : 'id',
                      ),
                    ),
                    child: Text(settings.localeCode.toUpperCase()),
                  ),
                ),
                GlassListItem(
                  headline: 'Auto-reconnect',
                  trailing: GlassSwitch(
                    value: settings.autoReconnect,
                    onChanged: (v) => notifier.update(
                      settings.copyWith(autoReconnect: v),
                    ),
                  ),
                ),
                GlassListItem(
                  headline: 'Haptic Feedback',
                  trailing: GlassSwitch(
                    value: settings.hapticFeedback,
                    onChanged: (v) => notifier.update(
                      settings.copyWith(hapticFeedback: v),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
