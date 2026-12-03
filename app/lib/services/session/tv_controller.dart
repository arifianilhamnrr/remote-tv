import 'dart:async';
import 'dart:typed_data';

import 'package:adb_dart/adb_dart.dart';
import 'package:atv_remote/atv_remote.dart';
import 'package:scrcpy_client/scrcpy_client.dart';

import '../../domain/models/connection_status.dart';
import '../../domain/models/remote_key.dart';
import '../../domain/models/tv_app_info.dart';

enum KeyAction { press, startLong, endLong }

/// Unified control abstraction implemented by ATV Remote v2, ADB, and scrcpy.
abstract interface class TvController {
  Set<TvCapability> get capabilities;
  bool get isConnected;
  Future<void> connect();
  Future<void> disconnect();
  Future<void> sendKey(RemoteKey key, {KeyAction action = KeyAction.press});
  Future<void> sendText(String text);
  Future<void> launchApp(TvAppInfo app);
}

/// Controller backed by Android TV Remote Protocol v2 (`AtvRemoteClient`).
final class AtvRemoteController implements TvController {
  AtvRemoteController({
    required this.host,
    required this.port,
    required this.identity,
  });

  final String host;
  final int port;
  final AtvIdentity identity;
  AtvRemoteClient? _client;

  AtvRemoteClient? get client => _client;

  @override
  Set<TvCapability> get capabilities => const {
        TvCapability.keys,
        TvCapability.volume,
        TvCapability.power,
        TvCapability.text,
        TvCapability.appLaunch,
      };

  @override
  bool get isConnected => _client != null && !_client!.isClosed;

  @override
  Future<void> connect() async {
    _client = await AtvRemoteClient.connect(
      host,
      port: port,
      identity: identity,
    );
  }

  @override
  Future<void> disconnect() async {
    final c = _client;
    _client = null;
    await c?.close();
  }

  @override
  Future<void> sendKey(
    RemoteKey key, {
    KeyAction action = KeyAction.press,
  }) async {
    final c = _client;
    if (c == null || c.isClosed) return;
    final dir = switch (action) {
      KeyAction.press => AtvKeyDirection.short,
      KeyAction.startLong => AtvKeyDirection.startLong,
      KeyAction.endLong => AtvKeyDirection.endLong,
    };
    c.sendKey(key.androidKeyCode, direction: dir);
  }

  @override
  Future<void> sendText(String text) async {
    final c = _client;
    if (c == null || c.isClosed || text.isEmpty) return;
    c.sendText(text);
  }

  @override
  Future<void> launchApp(TvAppInfo app) async {
    final c = _client;
    if (c == null || c.isClosed) return;
    final link = app.appLink;
    if (link != null && link.isNotEmpty) {
      c.launchApp(link);
    }
  }
}

/// Controller backed by pure Dart ADB over Wi-Fi (`AdbConnection`).
final class AdbController implements TvController {
  AdbController({
    required this.host,
    required this.port,
    required this.keyPair,
    this.onAwaitingAuthorization,
  });

  final String host;
  final int port;
  final AdbKeyPair keyPair;
  final void Function()? onAwaitingAuthorization;
  AdbConnection? _connection;

  AdbConnection? get connection => _connection;

  @override
  Set<TvCapability> get capabilities => const {
        TvCapability.keys,
        TvCapability.volume,
        TvCapability.power,
        TvCapability.text,
        TvCapability.appLaunch,
        TvCapability.shell,
        TvCapability.installApk,
        TvCapability.screenshot,
      };

  @override
  bool get isConnected => _connection != null && !_connection!.isClosed;

  @override
  Future<void> connect() async {
    _connection = await AdbConnection.connect(
      host,
      port: port,
      keyPair: keyPair,
      onAwaitingAuthorization: onAwaitingAuthorization,
    );
  }

  @override
  Future<void> disconnect() async {
    final c = _connection;
    _connection = null;
    await c?.close();
  }

  @override
  Future<void> sendKey(
    RemoteKey key, {
    KeyAction action = KeyAction.press,
  }) async {
    final c = _connection;
    if (c == null || c.isClosed) return;
    final flag = action == KeyAction.startLong ? '--longpress ' : '';
    if (action == KeyAction.endLong) return;
    await c.shell('input keyevent $flag${key.androidKeyCode}');
  }

  @override
  Future<void> sendText(String text) async {
    final c = _connection;
    if (c == null || c.isClosed || text.isEmpty) return;
    // Escape shell single quotes and replace newlines/spaces cleanly for `input text`.
    final normalized = text.replaceAll('\r', '').replaceAll('\n', ' ');
    final escaped = normalized
        .replaceAll('\\', '\\\\')
        .replaceAll(' ', '%s')
        .replaceAll("'", r"'\''");
    await c.shell("input text '$escaped'");
  }

  @override
  Future<void> launchApp(TvAppInfo app) async {
    final c = _connection;
    if (c == null || c.isClosed) return;
    if (app.packageName.isNotEmpty) {
      await c.shell(
        'monkey -p ${app.packageName} -c android.intent.category.LAUNCHER 1',
      );
    } else if (app.appLink != null) {
      await c.shell('am start -a android.intent.action.VIEW -d "${app.appLink}"');
    }
  }

  Future<List<TvAppInfo>> listInstalledApps() async {
    final c = _connection;
    if (c == null || c.isClosed) return const [];
    final res = await c.shell('pm list packages -3');
    final pkgs = res.stdout
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.startsWith('package:'))
        .map((line) => line.substring('package:'.length).trim())
        .where((pkg) => pkg.isNotEmpty)
        .toList()
      ..sort();
    return pkgs
        .map((pkg) => TvAppInfo(packageName: pkg, label: _prettifyPackage(pkg)))
        .toList();
  }

  Future<Uint8List> captureScreenshot() async {
    final c = _connection;
    if (c == null || c.isClosed) throw StateError('ADB not connected');
    const remote = '/data/local/tmp/remotetv_cap.png';
    await c.shell('screencap -p $remote');
    final sync = await c.openSync();
    try {
      return await sync.pull(remote);
    } finally {
      await sync.close();
      unawaited(c.shell('rm -f $remote'));
    }
  }

  Future<Map<String, String>> readDeviceProperties() async {
    final c = _connection;
    if (c == null || c.isClosed) return const {};
    final res = await c.shell(
      r'echo "model=$(getprop ro.product.model)"; '
      r'echo "brand=$(getprop ro.product.brand)"; '
      r'echo "android=$(getprop ro.build.version.release)"; '
      r'echo "sdk=$(getprop ro.build.version.sdk)"; '
      r'wm size; df -h /data | tail -n 1',
    );
    return {'raw': res.stdout.trim()};
  }

  Future<void> disableAdbOverWifi() async {
    final c = _connection;
    if (c == null || c.isClosed) return;
    await c.shell('setprop service.adb.tcp.port -1; stop adbd; start adbd');
  }

  static String _prettifyPackage(String pkg) {
    final parts = pkg.split('.');
    final last = parts.lastWhere(
      (p) => p != 'android' && p != 'tv' && p != 'app',
      orElse: () => parts.last,
    );
    if (last.isEmpty) return pkg;
    return last[0].toUpperCase() + last.substring(1);
  }
}

/// Controller backed by an active scrcpy control socket (ultra-low latency).
final class ScrcpyController implements TvController {
  ScrcpyController(this.session);

  final ScrcpySession session;
  bool _connected = true;

  @override
  Set<TvCapability> get capabilities => const {
        TvCapability.keys,
        TvCapability.volume,
        TvCapability.power,
        TvCapability.text,
        TvCapability.mirror,
        TvCapability.touch,
      };

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {
    _connected = false;
    await session.close();
  }

  @override
  Future<void> sendKey(
    RemoteKey key, {
    KeyAction action = KeyAction.press,
  }) async {
    if (!_connected) return;
    switch (action) {
      case KeyAction.press:
        await session.pressKey(key.androidKeyCode);
      case KeyAction.startLong:
        await session.sendKeycode(
          keycode: key.androidKeyCode,
          action: ScrcpyInputAction.down,
        );
      case KeyAction.endLong:
        await session.sendKeycode(
          keycode: key.androidKeyCode,
          action: ScrcpyInputAction.up,
        );
    }
  }

  @override
  Future<void> sendText(String text) => session.sendText(text);

  @override
  Future<void> launchApp(TvAppInfo app) async {}
}
