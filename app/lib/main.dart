import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass/liquid_glass.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'core/theme/app_theme.dart';
import 'features/home/adaptive_home_shell.dart';
import 'services/session/session_manager.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: RemoteTvApp()));
}

class RemoteTvApp extends ConsumerStatefulWidget {
  const RemoteTvApp({super.key});

  @override
  ConsumerState<RemoteTvApp> createState() => _RemoteTvAppState();
}

class _RemoteTvAppState extends ConsumerState<RemoteTvApp> {
  final LightSourceController _lightSource = LightSourceController();
  StreamSubscription<AccelerometerEvent>? _accelSub;
  bool _sensorActive = false;

  @override
  void dispose() {
    unawaited(_accelSub?.cancel());
    _lightSource.dispose();
    super.dispose();
  }

  void _syncSensor(bool enabled) {
    if (enabled == _sensorActive) return;
    _sensorActive = enabled;
    unawaited(_accelSub?.cancel());
    _accelSub = null;
    if (!enabled ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      _lightSource.resetToDefault();
      return;
    }
    _accelSub = accelerometerEventStream().listen((e) {
      _lightSource.updateFromGravity(-e.x, e.y);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    _syncSensor(settings.sensorHighlight);
    final isDark = settings.themeMode == ThemeMode.dark;

    return ListenableBuilder(
      listenable: _lightSource,
      builder: (context, _) {
        return GlassTheme(
          data: GlassThemeData(
            tier: settings.glassTier,
            lightDirection: _lightSource.direction,
            overLight: !isDark,
          ),
          child: MaterialApp(
            title: 'Remote TV',
            debugShowCheckedModeBanner: false,
            themeMode: settings.themeMode,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            home: const AdaptiveHomeShell(),
          ),
        );
      },
    );
  }
}
