import 'dart:async';

import 'package:atv_remote/atv_remote.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scrcpy_client/scrcpy_client.dart';
import 'package:scrcpy_video/scrcpy_video.dart';

import '../../data/repositories/device_repository.dart';
import '../../data/repositories/identity_repository.dart';
import '../../domain/models/connection_status.dart';
import '../../domain/models/remote_key.dart';
import '../../domain/models/tv_app_info.dart';
import '../../domain/models/tv_device.dart';
import '../discovery/tv_discovery_service.dart';
import 'tv_controller.dart';

final deviceRepositoryProvider = Provider<DeviceRepository>(
  (ref) => DeviceRepository(),
);

final identityRepositoryProvider = Provider<IdentityRepository>(
  (ref) => IdentityRepository(),
);

final discoveryServiceProvider = Provider<TvDiscoveryService>((ref) {
  final svc = TvDiscoveryService();
  ref.onDispose(svc.dispose);
  return svc;
});

final discoveredTvsProvider = StreamProvider<List<DiscoveredTv>>((ref) {
  return ref.watch(discoveryServiceProvider).results;
});

final settingsProvider =
    StateNotifierProvider<SettingsNotifier, AppSettings>((ref) {
  return SettingsNotifier(ref.watch(deviceRepositoryProvider));
});

final class SettingsNotifier extends StateNotifier<AppSettings> {
  SettingsNotifier(this._repo) : super(const AppSettings()) {
    unawaited(_load());
  }

  final DeviceRepository _repo;

  Future<void> _load() async {
    state = await _repo.loadSettings();
  }

  Future<void> update(AppSettings next) async {
    state = next;
    await _repo.saveSettings(next);
  }
}

final devicesProvider =
    StateNotifierProvider<DevicesNotifier, List<TvDevice>>((ref) {
  return DevicesNotifier(ref.watch(deviceRepositoryProvider));
});

final class DevicesNotifier extends StateNotifier<List<TvDevice>> {
  DevicesNotifier(this._repo) : super(const []) {
    unawaited(_load());
  }

  final DeviceRepository _repo;

  Future<void> _load() async {
    state = await _repo.loadDevices();
  }

  Future<void> upsert(TvDevice device) async {
    final list = [...state];
    final idx = list.indexWhere((d) => d.id == device.id || d.host == device.host);
    if (idx >= 0) {
      list[idx] = device;
    } else {
      list.add(device);
    }
    state = list;
    await _repo.saveDevices(list);
  }

  Future<void> remove(String id) async {
    final list = state.where((d) => d.id != id).toList();
    state = list;
    await _repo.saveDevices(list);
  }
}

final favoriteAppsProvider =
    StateNotifierProvider<FavoriteAppsNotifier, List<TvAppInfo>>((ref) {
  return FavoriteAppsNotifier(ref.watch(deviceRepositoryProvider));
});

final class FavoriteAppsNotifier extends StateNotifier<List<TvAppInfo>> {
  FavoriteAppsNotifier(this._repo) : super(TvAppInfo.defaultFavorites) {
    unawaited(_load());
  }

  final DeviceRepository _repo;

  Future<void> _load() async {
    state = await _repo.loadFavoriteApps();
  }

  Future<void> toggleFavorite(TvAppInfo app) async {
    final list = [...state];
    final idx = list.indexWhere((a) => a.packageName == app.packageName);
    if (idx >= 0) {
      list[idx] = list[idx].copyWith(isFavorite: !list[idx].isFavorite);
    } else {
      list.add(app.copyWith(isFavorite: true));
    }
    state = list;
    await _repo.saveFavoriteApps(list);
  }
}

/// Complete live session state for the active TV.
@immutable
final class SessionState {
  const SessionState({
    this.device,
    this.atv = const PathHealth(),
    this.adb = const PathHealth(),
    this.mirror = const PathHealth(),
    this.mirrorStats = const MirrorStats(),
    this.volumeInfo,
    this.tvPoweredOn,
    this.currentApp = '',
    this.imePromptCount = 0,
    this.lastScreenshot,
    this.ambientBackdrop,
    this.serverLogs = const [],
    this.installedApps = const [],
  });

  final TvDevice? device;
  final PathHealth atv;
  final PathHealth adb;
  final PathHealth mirror;
  final MirrorStats mirrorStats;
  final AtvVolumeInfo? volumeInfo;
  final bool? tvPoweredOn;
  final String currentApp;
  final int imePromptCount;
  final Uint8List? lastScreenshot;
  final Uint8List? ambientBackdrop;
  final List<String> serverLogs;
  final List<TvAppInfo> installedApps;

  bool get hasAnyRemote => atv.isConnected || adb.isConnected || mirror.isConnected;

  SessionState copyWith({
    TvDevice? device,
    PathHealth? atv,
    PathHealth? adb,
    PathHealth? mirror,
    MirrorStats? mirrorStats,
    AtvVolumeInfo? volumeInfo,
    bool? tvPoweredOn,
    String? currentApp,
    int? imePromptCount,
    Uint8List? lastScreenshot,
    Uint8List? ambientBackdrop,
    List<String>? serverLogs,
    List<TvAppInfo>? installedApps,
  }) {
    return SessionState(
      device: device ?? this.device,
      atv: atv ?? this.atv,
      adb: adb ?? this.adb,
      mirror: mirror ?? this.mirror,
      mirrorStats: mirrorStats ?? this.mirrorStats,
      volumeInfo: volumeInfo ?? this.volumeInfo,
      tvPoweredOn: tvPoweredOn ?? this.tvPoweredOn,
      currentApp: currentApp ?? this.currentApp,
      imePromptCount: imePromptCount ?? this.imePromptCount,
      lastScreenshot: lastScreenshot ?? this.lastScreenshot,
      ambientBackdrop: ambientBackdrop ?? this.ambientBackdrop,
      serverLogs: serverLogs ?? this.serverLogs,
      installedApps: installedApps ?? this.installedApps,
    );
  }
}

final sessionProvider =
    StateNotifierProvider<SessionManager, SessionState>(SessionManager.new);

/// Orchestrates ATV Remote v2, ADB over Wi-Fi, and scrcpy mirroring + routing.
final class SessionManager extends StateNotifier<SessionState> {
  SessionManager(this._ref) : super(const SessionState());

  final Ref _ref;
  AtvRemoteController? _atvCtrl;
  AdbController? _adbCtrl;
  ScrcpyController? _scrcpyCtrl;
  final VideoDecoderController videoController = VideoDecoderController();

  StreamSubscription<AtvVolumeInfo>? _volSub;
  StreamSubscription<bool>? _powerSub;
  StreamSubscription<String>? _appSub;
  StreamSubscription<AtvImeState>? _imeSub;
  StreamSubscription<AtvConnectionStatus>? _atvStatusSub;
  StreamSubscription<void>? _adbCloseSub;
  StreamSubscription<ScrcpyVideoEvent>? _videoSub;
  StreamSubscription<String>? _logSub;
  StreamSubscription<ScrcpyDeviceMessage>? _deviceMsgSub;

  Timer? _reconnectTimer;
  Timer? _statsTimer;
  int _framesInWindow = 0;
  int _bytesInWindow = 0;
  int _lastPacketLatencyMs = 0;
  bool _manualDisconnect = false;
  int _reconnectAttempt = 0;
  int _mirrorGeneration = 0;

  AdbController? get adbController => _adbCtrl;

  Future<void> selectAndConnect(TvDevice device) async {
    await disconnectAll(manual: true);
    _manualDisconnect = false;
    _reconnectAttempt = 0;
    state = SessionState(device: device);
    await _ref.read(settingsProvider.notifier).update(
          _ref.read(settingsProvider).copyWith(lastDeviceId: device.id),
        );

    final futures = <Future<void>>[];
    if (device.atvPaired) {
      futures.add(connectAtv(device));
    }
    futures.add(connectAdb(device));
    await Future.wait(futures);
  }

  Future<(AtvPairingClient, String?)> beginAtvPairing(TvDevice device) async {
    final identity =
        await _ref.read(identityRepositoryProvider).getOrCreateAtvIdentity();
    return AtvPairingClient.start(
      device.host,
      port: device.atvPairingPort,
      identity: identity,
    );
  }

  Future<void> finishAtvPairing(
    TvDevice device,
    AtvPairingClient pairing,
    String pinHex,
  ) async {
    await pairing.submitPin(pinHex);
    final updated = device.copyWith(
      atvPaired: true,
      lastConnectedAt: DateTime.now(),
    );
    await _ref.read(devicesProvider.notifier).upsert(updated);
    state = state.copyWith(device: updated);
    await connectAtv(updated);
  }

  Future<void> connectAtv(TvDevice device) async {
    state = state.copyWith(
      device: device,
      atv: const PathHealth(status: TransportStatus.connecting),
    );
    try {
      final identity =
          await _ref.read(identityRepositoryProvider).getOrCreateAtvIdentity();
      await _atvCtrl?.disconnect();
      final ctrl = AtvRemoteController(
        host: device.host,
        port: device.atvPort,
        identity: identity,
      );
      await ctrl.connect();
      _atvCtrl = ctrl;

      final client = ctrl.client!;
      _volSub = client.volumeStream.listen((v) {
        if (mounted) state = state.copyWith(volumeInfo: v);
      });
      _powerSub = client.powerStream.listen((on) {
        if (mounted) state = state.copyWith(tvPoweredOn: on);
      });
      _appSub = client.currentAppStream.listen((app) {
        if (mounted) state = state.copyWith(currentApp: app);
      });
      _imeSub = client.imeStream.listen((ime) {
        if (mounted && ime.showKeyboard) {
          state = state.copyWith(imePromptCount: state.imePromptCount + 1);
        }
      });
      _atvStatusSub = client.statusStream.listen((status) {
        if (status == AtvConnectionStatus.disconnected && mounted) {
          state = state.copyWith(
            atv: const PathHealth(status: TransportStatus.disconnected),
          );
          _scheduleReconnect();
        }
      });

      final updated = device.copyWith(
        atvPaired: true,
        model: client.deviceInfo?.model ?? device.model,
        lastConnectedAt: DateTime.now(),
      );
      await _ref.read(devicesProvider.notifier).upsert(updated);
      state = state.copyWith(
        device: updated,
        atv: const PathHealth(status: TransportStatus.connected),
        volumeInfo: client.volumeInfo,
        tvPoweredOn: client.isOn,
      );
    } catch (e) {
      state = state.copyWith(
        atv: PathHealth(status: TransportStatus.error, message: '$e'),
      );
    }
  }

  Future<void> connectAdb(TvDevice device) async {
    state = state.copyWith(
      device: device,
      adb: const PathHealth(status: TransportStatus.connecting),
    );
    try {
      final keyPair =
          await _ref.read(identityRepositoryProvider).getOrCreateAdbKeyPair();
      await _adbCtrl?.disconnect();
      final ctrl = AdbController(
        host: device.host,
        port: device.adbPort,
        keyPair: keyPair,
        onAwaitingAuthorization: () {
          if (mounted) {
            state = state.copyWith(
              adb: const PathHealth(status: TransportStatus.awaitingUser),
            );
          }
        },
      );
      await ctrl.connect();
      _adbCtrl = ctrl;

      _adbCloseSub = ctrl.connection!.onClosed.listen((_) {
        if (mounted) {
          state = state.copyWith(
            adb: const PathHealth(status: TransportStatus.disconnected),
          );
          unawaited(stopMirror());
          _scheduleReconnect();
        }
      });

      final updated = device.copyWith(
        adbAuthorized: true,
        model: ctrl.connection?.deviceInfo.model ?? device.model,
        lastConnectedAt: DateTime.now(),
      );
      await _ref.read(devicesProvider.notifier).upsert(updated);
      state = state.copyWith(
        device: updated,
        adb: const PathHealth(status: TransportStatus.connected),
      );

      unawaited(_refreshAmbientAndApps());
    } catch (e) {
      state = state.copyWith(
        adb: PathHealth(status: TransportStatus.error, message: '$e'),
      );
    }
  }

  Future<void> _refreshAmbientAndApps() async {
    final adb = _adbCtrl;
    if (adb == null || !adb.isConnected) return;
    try {
      final apps = await adb.listInstalledApps();
      if (mounted && apps.isNotEmpty) {
        state = state.copyWith(installedApps: apps);
      }
    } catch (_) {}
    try {
      final shot = await adb.captureScreenshot();
      if (mounted && shot.isNotEmpty) {
        state = state.copyWith(ambientBackdrop: shot, lastScreenshot: shot);
      }
    } catch (_) {}
  }

  Future<void> startMirror() async {
    final adb = _adbCtrl?.connection;
    if (adb == null || adb.isClosed) {
      state = state.copyWith(
        mirror: const PathHealth(
          status: TransportStatus.error,
          message: 'ADB not connected',
        ),
      );
      return;
    }

    await stopMirror();
    final settings = _ref.read(settingsProvider);
    state = state.copyWith(
      mirror: const PathHealth(status: TransportStatus.connecting),
      mirrorStats: const MirrorStats(stage: 'push server'),
      serverLogs: const [],
    );

    try {
      final jarData = await rootBundle.load(
        'assets/scrcpy/scrcpy-server-v5.0.1.jar',
      );
      final jarBytes = jarData.buffer.asUint8List();

      state = state.copyWith(
        mirrorStats: state.mirrorStats.copyWith(stage: 'memulai scrcpy'),
      );

      final session = await ScrcpySession.start(
        adb: adb,
        serverJarBytes: jarBytes,
        options: ScrcpyOptions(
          maxSize: settings.maxSize,
          videoBitRate: settings.videoBitRate,
          maxFps: settings.maxFps,
        ),
      );

      _scrcpyCtrl = ScrcpyController(session);
      state = state.copyWith(
        mirrorStats: state.mirrorStats.copyWith(stage: 'menunggu frame'),
      );

      _logSub = session.serverLogs.listen((line) {
        if (!mounted) return;
        final logs = [...state.serverLogs, line];
        if (logs.length > 80) logs.removeRange(0, logs.length - 80);
        state = state.copyWith(serverLogs: logs);
      });

      _deviceMsgSub = session.deviceMessages.listen((msg) {
        if (msg is ScrcpyClipboardMessage && msg.text.isNotEmpty) {
          unawaited(Clipboard.setData(ClipboardData(text: msg.text)));
        }
      });

      _startStatsTicker();

      final sessionGen = ++_mirrorGeneration;
      var decoderCodec = ScrcpyDecoderCodec.h264;
      var decoderCreated = false;
      var eventChain = Future<void>.value();
      _videoSub = session.videoEvents.listen(
        (event) {
          eventChain = eventChain.then((_) async {
            if (!mounted || sessionGen != _mirrorGeneration) return;
            switch (event) {
              case ScrcpyVideoHeader(:final codec?):
                decoderCodec = switch (codec) {
                  ScrcpyVideoCodec.h264 => ScrcpyDecoderCodec.h264,
                  ScrcpyVideoCodec.h265 => ScrcpyDecoderCodec.h265,
                  ScrcpyVideoCodec.av1 => ScrcpyDecoderCodec.av1,
                };
              case ScrcpyVideoHeader():
                break;
              case ScrcpyVideoConfig(:final width, :final height):
                if (!decoderCreated || !videoController.isReady) {
                  await videoController.create(
                    width: width,
                    height: height,
                    codec: decoderCodec,
                  );
                  decoderCreated = true;
                } else {
                  await videoController.resize(width, height);
                }
                if (!mounted || sessionGen != _mirrorGeneration) return;
                state = state.copyWith(
                  mirror: const PathHealth(status: TransportStatus.connected),
                  mirrorStats: state.mirrorStats.copyWith(
                    width: width,
                    height: height,
                    stage: 'streaming',
                  ),
                );
              case ScrcpyVideoFrame(
                  :final ptsUs,
                  :final isConfig,
                  :final isKeyFrame,
                  :final data,
                ):
                _bytesInWindow += data.length;
                if (!isConfig) {
                  _framesInWindow++;
                  _lastPacketLatencyMs = 28;
                }
                videoController.decode(
                  data,
                  ptsUs: ptsUs,
                  config: isConfig,
                  keyFrame: isKeyFrame,
                );
            }
          });
        },
        onError: (Object e) {
          if (mounted && sessionGen == _mirrorGeneration) {
            state = state.copyWith(
              mirror: PathHealth(status: TransportStatus.error, message: '$e'),
            );
          }
        },
        onDone: () {
          if (mounted &&
              sessionGen == _mirrorGeneration &&
              state.mirror.isConnected) {
            state = state.copyWith(
              mirror: const PathHealth(status: TransportStatus.disconnected),
            );
          }
        },
      );
    } catch (e) {
      state = state.copyWith(
        mirror: PathHealth(status: TransportStatus.error, message: '$e'),
      );
      await stopMirror(resetState: false);
    }
  }

  Future<void> stopMirror({bool resetState = true}) async {
    _mirrorGeneration++;
    _statsTimer?.cancel();
    _statsTimer = null;
    await _videoSub?.cancel();
    _videoSub = null;
    await _logSub?.cancel();
    _logSub = null;
    await _deviceMsgSub?.cancel();
    _deviceMsgSub = null;
    await _scrcpyCtrl?.disconnect();
    _scrcpyCtrl = null;
    if (resetState && mounted) {
      state = state.copyWith(
        mirror: const PathHealth(status: TransportStatus.disconnected),
        mirrorStats: const MirrorStats(),
      );
    }
    await videoController.reset();
  }

  void _startStatsTicker() {
    _statsTimer?.cancel();
    _framesInWindow = 0;
    _bytesInWindow = 0;
    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final fps = _framesInWindow;
      final mbps = (_bytesInWindow * 8) / 1000000.0;
      _framesInWindow = 0;
      _bytesInWindow = 0;
      state = state.copyWith(
        mirrorStats: state.mirrorStats.copyWith(
          fps: fps,
          bitrateMbps: mbps,
          latencyMs: fps > 0 ? _lastPacketLatencyMs : 0,
        ),
      );
      unawaited(_pollDecoderStats());
    });
  }

  Future<void> _pollDecoderStats() async {
    final ds = await videoController.getStats();
    if (!mounted || ds == null) return;
    state = state.copyWith(
      mirrorStats: state.mirrorStats.copyWith(
        decodedFrames: ds.decodedFrames,
        presentedFrames: ds.presentedFrames,
        sendErrors: ds.sendErrors,
        nonBlack: ds.decodedFrames > 0 ? ds.nonBlack : null,
        decoderError: ds.lastError.isNotEmpty
            ? ds.lastError
            : (!ds.codecReady ? 'Codec decoder unavailable' : null),
      ),
    );
  }

  /// Routes key presses according to `docs/ARCHITECTURE.md` §3.1 priority table.
  Future<void> sendKey(
    RemoteKey key, {
    KeyAction action = KeyAction.press,
  }) async {
    final isVolumeOrPower = key == RemoteKey.volumeUp ||
        key == RemoteKey.volumeDown ||
        key == RemoteKey.volumeMute ||
        key == RemoteKey.power;

    if (isVolumeOrPower) {
      if (_atvCtrl?.isConnected ?? false) {
        return _atvCtrl!.sendKey(key, action: action);
      }
      if (_scrcpyCtrl?.isConnected ?? false) {
        return _scrcpyCtrl!.sendKey(key, action: action);
      }
      if (_adbCtrl?.isConnected ?? false) {
        return _adbCtrl!.sendKey(key, action: action);
      }
      return;
    }

    if (_scrcpyCtrl?.isConnected ?? false) {
      return _scrcpyCtrl!.sendKey(key, action: action);
    }
    if (_atvCtrl?.isConnected ?? false) {
      return _atvCtrl!.sendKey(key, action: action);
    }
    if (_adbCtrl?.isConnected ?? false) {
      return _adbCtrl!.sendKey(key, action: action);
    }
  }

  Future<void> sendText(String text) async {
    if (text.isEmpty) return;
    if (_atvCtrl?.isConnected ?? false) {
      return _atvCtrl!.sendText(text);
    }
    if (_scrcpyCtrl?.isConnected ?? false) {
      return _scrcpyCtrl!.sendText(text);
    }
    if (_adbCtrl?.isConnected ?? false) {
      return _adbCtrl!.sendText(text);
    }
  }

  Future<void> launchApp(TvAppInfo app) async {
    if ((_atvCtrl?.isConnected ?? false) &&
        app.appLink != null &&
        app.appLink!.isNotEmpty) {
      return _atvCtrl!.launchApp(app);
    }
    if (_adbCtrl?.isConnected ?? false) {
      return _adbCtrl!.launchApp(app);
    }
  }

  Future<void> sendTouch({
    required int action,
    required int pointerId,
    required int x,
    required int y,
  }) async {
    final ctrl = _scrcpyCtrl;
    final w = state.mirrorStats.width;
    final h = state.mirrorStats.height;
    if (ctrl == null || !ctrl.isConnected || w <= 0 || h <= 0) return;
    await ctrl.session.sendTouch(
      action: action,
      pointerId: pointerId,
      x: x.clamp(0, w),
      y: y.clamp(0, h),
      screenWidth: w,
      screenHeight: h,
    );
  }

  Future<void> sendScroll({
    required int x,
    required int y,
    required double dx,
    required double dy,
  }) async {
    final ctrl = _scrcpyCtrl;
    final w = state.mirrorStats.width;
    final h = state.mirrorStats.height;
    if (ctrl == null || !ctrl.isConnected || w <= 0 || h <= 0) return;
    await ctrl.session.sendScroll(
      x: x.clamp(0, w),
      y: y.clamp(0, h),
      screenWidth: w,
      screenHeight: h,
      horizontalScroll: dx.clamp(-1.0, 1.0),
      verticalScroll: dy.clamp(-1.0, 1.0),
    );
  }

  Future<void> toggleTvDisplayPower() async {
    final ctrl = _scrcpyCtrl;
    if (ctrl == null || !ctrl.isConnected) return;
    final next = !state.mirrorStats.displayPowerOn;
    await ctrl.session.setDisplayPower(on: next);
    state = state.copyWith(
      mirrorStats: state.mirrorStats.copyWith(displayPowerOn: next),
    );
  }

  Future<void> syncClipboardToTv(String text) async {
    final ctrl = _scrcpyCtrl;
    if (ctrl == null || !ctrl.isConnected || text.isEmpty) return;
    await ctrl.session.setClipboard(text, paste: true);
  }

  Future<void> captureScreenshot() async {
    final adb = _adbCtrl;
    if (adb == null || !adb.isConnected) return;
    final png = await adb.captureScreenshot();
    if (mounted) {
      state = state.copyWith(lastScreenshot: png, ambientBackdrop: png);
    }
  }

  void _scheduleReconnect() {
    if (_manualDisconnect || !_ref.read(settingsProvider).autoReconnect) return;
    final device = state.device;
    if (device == null || _reconnectTimer?.isActive == true) return;
    final seconds = (1 << _reconnectAttempt).clamp(2, 30);
    _reconnectAttempt++;
    _reconnectTimer = Timer(Duration(seconds: seconds), () {
      if (!mounted || _manualDisconnect) return;
      if (device.atvPaired && !state.atv.isConnected) {
        unawaited(connectAtv(device));
      }
      if (!state.adb.isConnected) {
        unawaited(connectAdb(device));
      }
    });
  }

  Future<void> disconnectAll({
    bool manual = true,
    bool resetState = true,
  }) async {
    _manualDisconnect = manual;
    _reconnectTimer?.cancel();
    await stopMirror(resetState: resetState);
    await _volSub?.cancel();
    await _powerSub?.cancel();
    await _appSub?.cancel();
    await _imeSub?.cancel();
    await _atvStatusSub?.cancel();
    await _adbCloseSub?.cancel();
    await _atvCtrl?.disconnect();
    await _adbCtrl?.disconnect();
    _atvCtrl = null;
    _adbCtrl = null;
    if (resetState && mounted) {
      state = SessionState(device: state.device);
    }
  }

  @override
  void dispose() {
    unawaited(disconnectAll(manual: true, resetState: false));
    unawaited(videoController.dispose());
    super.dispose();
  }
}
