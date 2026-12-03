import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass/liquid_glass.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../domain/models/tv_app_info.dart';
import '../../services/session/session_manager.dart';

/// Launcher for favorite TV apps and ADB-enumerated installed packages.
class AppsScreen extends ConsumerWidget {
  const AppsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final s = AppStrings(settings.localeCode);
    final favorites = ref.watch(favoriteAppsProvider);
    final session = ref.watch(sessionProvider);
    final mgr = ref.read(sessionProvider.notifier);
    final theme = GlassTheme.of(context);

    final favList = favorites.where((a) => a.isFavorite).toList();
    final combined = <String, TvAppInfo>{
      for (final app in favorites) app.packageName: app,
      for (final pkg in session.installedApps)
        pkg.packageName: favorites.firstWhere(
          (f) => f.packageName == pkg.packageName,
          orElse: () => pkg,
        ),
    }.values.toList();

    final screenWidth = MediaQuery.sizeOf(context).width;
    final compact = screenWidth < 395;

    return Stack(
      children: [
        ListView(
          padding: EdgeInsets.fromLTRB(
            compact ? 14 : 20,
            compact ? 12 : 20,
            compact ? 14 : 20,
            108,
          ),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.tabApps,
                    style: compact
                        ? Theme.of(context).textTheme.titleLarge
                        : Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                if (session.adb.isConnected)
                  GlassButton(
                    icon: LucideIcons.refreshCw,
                    circular: true,
                    size: 44,
                    semanticLabel: 'Refresh',
                    onPressed: () async {
                      final apps = await mgr.adbController?.listInstalledApps();
                      if (apps != null && context.mounted) {
                        GlassToast.show(
                          context,
                          message: '${apps.length} packages',
                          icon: LucideIcons.packageCheck,
                        );
                      }
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              s.favoriteApps,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: theme.mutedInkColor,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final app in favList)
                  GlassChip(
                    icon: LucideIcons.play,
                    label: app.label,
                    showCheckmark: false,
                    onTap: () => mgr.launchApp(app),
                  ),
              ],
            ),
            const SizedBox(height: 22),
            GlassListGroup(
              style: GlassListStyle.separated,
              useSolidRows: true,
              items: [
                for (final app in combined)
                  GlassListItem(
                    leading: const Icon(LucideIcons.appWindow, size: 22),
                    headline: app.label,
                    supportingText: app.packageName,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GestureDetector(
                          onTap: () => ref
                              .read(favoriteAppsProvider.notifier)
                              .toggleFavorite(app),
                          child: Icon(
                            app.isFavorite ? LucideIcons.star : LucideIcons.starOff,
                            size: 18,
                            color: app.isFavorite
                                ? GlassTokens.signalBlue
                                : theme.mutedInkColor,
                          ),
                        ),
                        const SizedBox(width: 12),
                        GlassInnerButton(
                          width: 72,
                          height: 34,
                          accent: true,
                          onPressed: () => mgr.launchApp(app),
                          child: const Text('Buka', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ScrollEdgeBlur(fromTop: true),
        ),
        const Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: ScrollEdgeBlur(fromTop: false, height: 48),
        ),
      ],
    );
  }
}
