import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass/liquid_glass.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:remote_tv/core/l10n/app_strings.dart';
import 'package:remote_tv/core/theme/app_theme.dart';
import 'package:remote_tv/domain/models/remote_key.dart';
import 'package:remote_tv/domain/models/tv_device.dart';
import 'package:remote_tv/features/devices/devices_screen.dart';
import 'package:remote_tv/features/home/adaptive_home_shell.dart';
import 'package:remote_tv/features/mirror/mirror_screen.dart';
import 'package:remote_tv/features/remote/remote_screen.dart';
import 'package:remote_tv/services/input/keyboard_shortcut_mapper.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('TvDevice JSON serialization roundtrips', () {
    final now = DateTime.utc(2026, 12, 3, 19, 30);
    final dev = TvDevice(
      id: '192.168.1.20',
      name: 'Living Room TV',
      host: '192.168.1.20',
      atvPaired: true,
      adbAuthorized: true,
      model: 'Chromecast',
      lastConnectedAt: now,
    );
    final decoded = TvDevice.fromJson(dev.toJson());
    expect(decoded.id, dev.id);
    expect(decoded.name, 'Living Room TV');
    expect(decoded.atvPaired, isTrue);
    expect(decoded.adbAuthorized, isTrue);
    expect(decoded.model, 'Chromecast');
    expect(decoded.lastConnectedAt, now);
  });

  test('KeyboardShortcutMapper maps desktop navigation and media keys', () {
    expect(KeyboardShortcutMapper.mapLogicalKey(LogicalKeyboardKey.arrowUp), RemoteKey.dpadUp);
    expect(KeyboardShortcutMapper.mapLogicalKey(LogicalKeyboardKey.enter), RemoteKey.dpadCenter);
    expect(KeyboardShortcutMapper.mapLogicalKey(LogicalKeyboardKey.backspace), RemoteKey.del);
    expect(KeyboardShortcutMapper.mapLogicalKey(LogicalKeyboardKey.escape), RemoteKey.back);
    expect(KeyboardShortcutMapper.mapLogicalKey(LogicalKeyboardKey.home), RemoteKey.home);
    expect(KeyboardShortcutMapper.mapLogicalKey(LogicalKeyboardKey.space), RemoteKey.playPause);
    expect(KeyboardShortcutMapper.mapLogicalKey(LogicalKeyboardKey.equal), RemoteKey.volumeUp);
    expect(KeyboardShortcutMapper.mapLogicalKey(LogicalKeyboardKey.minus), RemoteKey.volumeDown);
  });

  test('AppStrings switches cleanly between Indonesian and English', () {
    const id = AppStrings('id');
    const en = AppStrings('en');
    expect(id.tabDevices, 'Perangkat');
    expect(en.tabDevices, 'Devices');
    expect(id.qualityBalanced, 'Seimbang');
    expect(en.qualityBalanced, 'Balanced');
  });

  testWidgets('AdaptiveHomeShell renders phone tab bar and desktop split view', (tester) async {
    SharedPreferences.setMockInitialValues({});

    // Phone layout (412 x 860)
    tester.view.physicalSize = const Size(412, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: GlassTheme(
          data: const GlassThemeData(tier: GlassRenderTier.opaque),
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const AdaptiveHomeShell(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.descendant(of: find.byType(GlassTabBar), matching: find.text('Remote')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byType(GlassTabBar), matching: find.text('Mirror')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byType(GlassTabBar), matching: find.text('Aplikasi')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byType(GlassTabBar), matching: find.text('Perangkat')),
      findsOneWidget,
    );

    // Mirror appears above remote controls on small/mobile screens.
    final mobileMirror = find.descendant(
      of: find.byType(RemoteScreen),
      matching: find.byType(MirrorScreen),
    );
    expect(mobileMirror, findsOneWidget);
    final mobilePad = find.descendant(
      of: find.byType(RemoteScreen),
      matching: find.byType(RemoteControlPad),
    );
    expect(mobilePad, findsOneWidget);
    expect(
      tester.getRect(mobileMirror).bottom,
      lessThanOrEqualTo(tester.getRect(mobilePad).top),
    );

    // Quick app launch pills live inside RemoteControlPad.
    expect(
      find.descendant(of: mobilePad, matching: find.text('YouTube')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: mobilePad, matching: find.text('Netflix')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: mobilePad, matching: find.text('Prime Video')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: mobilePad, matching: find.text('Spotify')),
      findsOneWidget,
    );

    // Desktop split layout (1280 x 800)
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pump();
    expect(find.text('Mulai Mirror (scrcpy)'), findsNothing);
    expect(find.text('OK'), findsOneWidget);

    // Scan buttons sit on a single horizontal line in the sidebar.
    final scanChip = find.descendant(
      of: find.byType(DevicesScreen),
      matching: find.widgetWithIcon(GlassChip, LucideIcons.radar),
    );
    final subnetChip = find.descendant(
      of: find.byType(DevicesScreen),
      matching: find.widgetWithIcon(GlassChip, LucideIcons.network),
    );
    expect(scanChip, findsOneWidget);
    expect(subnetChip, findsOneWidget);
    expect(
      (tester.getRect(scanChip).top - tester.getRect(subnetChip).top).abs(),
      lessThan(1.0),
    );

    // Desktop RemoteControlPad contains quick apps cleanly.
    final desktopPad = find.byType(RemoteControlPad);
    expect(
      find.descendant(of: desktopPad, matching: find.text('YouTube')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: desktopPad, matching: find.text('Spotify')),
      findsOneWidget,
    );
  });

  testWidgets('Saved device badges fit on a single row in narrow sidebar', (tester) async {
    SharedPreferences.setMockInitialValues({
      'remote_tv.devices.v1':
          '[{"id":"192.168.0.102","name":"adb-ZTEATV4001","host":"192.168.0.102","adbPort":5555}]',
    });

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: GlassTheme(
          data: const GlassThemeData(tier: GlassRenderTier.opaque),
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const AdaptiveHomeShell(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final atv = find.descendant(
      of: find.byType(DevicesScreen),
      matching: find.widgetWithText(GlassBadge, 'ATV'),
    );
    final adb = find.descendant(
      of: find.byType(DevicesScreen),
      matching: find.widgetWithText(GlassBadge, 'ADB'),
    );
    final mirror = find.descendant(
      of: find.byType(DevicesScreen),
      matching: find.widgetWithText(GlassBadge, 'MIRROR'),
    );
    expect(atv, findsOneWidget);
    expect(adb, findsOneWidget);
    expect(mirror, findsOneWidget);
    expect(
      (tester.getRect(atv).top - tester.getRect(mirror).top).abs(),
      lessThan(1.0),
    );
  });

  testWidgets('iPhone SE Gen 2 (375x667) renders compact mirror, remote, inline keyboard, and tabs', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: GlassTheme(
          data: const GlassThemeData(tier: GlassRenderTier.opaque),
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const AdaptiveHomeShell(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);

    final tabBarRect = tester.getRect(find.byType(GlassTabBar));
    expect(tabBarRect.right, lessThanOrEqualTo(375));
    expect(tabBarRect.bottom, lessThanOrEqualTo(667));

    final mobileMirror = find.descendant(
      of: find.byType(RemoteScreen),
      matching: find.byType(MirrorScreen),
    );
    final mobilePad = find.descendant(
      of: find.byType(RemoteScreen),
      matching: find.byType(RemoteControlPad),
    );
    expect(mobileMirror, findsOneWidget);
    expect(mobilePad, findsOneWidget);
    expect(
      tester.getRect(mobileMirror).bottom,
      lessThanOrEqualTo(tester.getRect(mobilePad).top),
    );
    expect(
      find.descendant(of: mobilePad, matching: find.byType(TextField)),
      findsOneWidget,
    );

    // Switch through mobile tabs on 375x667 without layout errors.
    for (final label in ['Perangkat', 'Mirror', 'Aplikasi', 'Remote']) {
      await tester.tap(
        find.descendant(of: find.byType(GlassTabBar), matching: find.text(label)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Tablet sizes (768x1024 and 1024x768) keep pairing sidebar and controls accessible', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(768, 1024);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: GlassTheme(
          data: const GlassThemeData(tier: GlassRenderTier.opaque),
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const AdaptiveHomeShell(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);

    // Tablet portrait opens pairing/scan drawer and keeps toggle reachable.
    expect(find.byType(DevicesScreen), findsOneWidget);
    expect(find.byType(MirrorScreen), findsOneWidget);
    expect(find.byType(RemoteControlPad), findsOneWidget);

    await tester.tap(find.byIcon(LucideIcons.panelLeft));
    await tester.pump();
    expect(find.byType(DevicesScreen), findsNothing);

    await tester.tap(find.byIcon(LucideIcons.panelLeft));
    await tester.pump();
    expect(find.byType(DevicesScreen), findsOneWidget);

    // Tablet landscape (1024x768) shows all 3 panels inline.
    tester.view.physicalSize = const Size(1024, 768);
    await tester.pump();
    expect(tester.takeException(), isNull);

    final devRect = tester.getRect(find.byType(DevicesScreen));
    final mirrorRect = tester.getRect(find.byType(MirrorScreen));
    final remoteRect = tester.getRect(find.byType(RemoteControlPad));
    expect(devRect.right, lessThanOrEqualTo(mirrorRect.left + 1));
    expect(mirrorRect.right, lessThanOrEqualTo(remoteRect.left + 1));
  });
}
