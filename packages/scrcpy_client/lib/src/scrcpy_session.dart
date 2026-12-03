import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:adb_dart/adb_dart.dart';

import 'scrcpy_control.dart';
import 'scrcpy_options.dart';
import 'scrcpy_video_stream.dart';

/// Active scrcpy mirroring + control session over an [AdbConnection].
final class ScrcpySession {
  ScrcpySession._({
    required this.options,
    required AdbStream shellStream,
    required AdbStream videoStream,
    AdbStream? controlStream,
    required bool usesShellV2,
  })  : _shellStream = shellStream,
        _videoStream = videoStream,
        _controlStream = controlStream {
    final v2Decoder = usesShellV2 ? ShellV2Decoder() : null;
    _shellSub = shellStream.stream.listen(
      (chunk) {
        if (v2Decoder != null) {
          for (final pkt in v2Decoder.add(chunk)) {
            if (pkt.id == ShellV2PacketId.stdout ||
                pkt.id == ShellV2PacketId.stderr) {
              _emitLog(utf8.decode(pkt.payload, allowMalformed: true));
            }
          }
        } else {
          _emitLog(utf8.decode(chunk, allowMalformed: true));
        }
      },
      onError: (Object e) => _emitLog('Server log error: $e'),
      onDone: () => _emitLog('scrcpy-server exited'),
    );

    if (controlStream != null) {
      final parser = ScrcpyDeviceMessageParser();
      _controlSub = controlStream.stream.listen(
        (chunk) {
          try {
            for (final msg in parser.add(chunk)) {
              if (!_deviceMessageController.isClosed) {
                _deviceMessageController.add(msg);
              }
            }
          } catch (e) {
            _emitLog('Control parse error: $e');
          }
        },
        onError: (Object e) => _emitLog('Control stream error: $e'),
      );
    }

    videoEvents = ScrcpyVideoStreamParser(
      videoStream,
      expectDummyByte: options.sendDummyByte,
      expectDeviceMeta: options.sendDeviceMeta,
    ).events();
  }

  final ScrcpyOptions options;
  final AdbStream _shellStream;
  final AdbStream _videoStream;
  final AdbStream? _controlStream;

  late final StreamSubscription<Uint8List> _shellSub;
  StreamSubscription<Uint8List>? _controlSub;
  final StreamController<String> _logController =
      StreamController<String>.broadcast();
  final StreamController<ScrcpyDeviceMessage> _deviceMessageController =
      StreamController<ScrcpyDeviceMessage>.broadcast();

  late final Stream<ScrcpyVideoEvent> videoEvents;
  Stream<String> get serverLogs => _logController.stream;
  Stream<ScrcpyDeviceMessage> get deviceMessages =>
      _deviceMessageController.stream;

  bool _closed = false;

  /// Pushes `scrcpy-server` if needed, launches it via ADB, and opens
  /// video (+ optional control) sockets directly via `localabstract:`.
  static Future<ScrcpySession> start({
    required AdbConnection adb,
    required Uint8List serverJarBytes,
    ScrcpyOptions? options,
    Duration socketWaitTimeout = const Duration(seconds: 8),
  }) async {
    final opts = options ?? ScrcpyOptions();

    final sync = await adb.openSync();
    try {
      final stat = await sync.stat(opts.remoteServerPath);
      if (!stat.exists || stat.size != serverJarBytes.length) {
        await sync.push(opts.remoteServerPath, serverJarBytes);
      }
    } finally {
      await sync.close();
    }

    final usesShellV2 = adb.deviceInfo.supportsShellV2;
    final prefix = usesShellV2 ? 'shell,v2,raw:' : 'shell:';
    final shellStream = await adb.openRaw('$prefix${opts.buildServerCommand()}');

    try {
      final videoStream = await _connectSocketWithRetry(
        adb,
        'localabstract:${opts.socketName}',
        timeout: socketWaitTimeout,
      );

      AdbStream? controlStream;
      if (opts.control) {
        controlStream = await _connectSocketWithRetry(
          adb,
          'localabstract:${opts.socketName}',
          timeout: const Duration(seconds: 3),
        );
      }

      return ScrcpySession._(
        options: opts,
        shellStream: shellStream,
        videoStream: videoStream,
        controlStream: controlStream,
        usesShellV2: usesShellV2,
      );
    } catch (_) {
      await shellStream.close();
      rethrow;
    }
  }

  static Future<AdbStream> _connectSocketWithRetry(
    AdbConnection adb,
    String destination, {
    required Duration timeout,
  }) async {
    final deadline = DateTime.now().add(timeout);
    Object? lastError;
    var delayMs = 60;
    while (DateTime.now().isBefore(deadline)) {
      try {
        return await adb.openRaw(
          destination,
          timeout: const Duration(seconds: 2),
        );
      } catch (e) {
        lastError = e;
        await Future<void>.delayed(Duration(milliseconds: delayMs));
        delayMs = (delayMs * 1.4).round().clamp(60, 250);
      }
    }
    throw StateError(
      'Failed to open scrcpy socket $destination within $timeout: $lastError',
    );
  }

  Future<void> _sendControl(Uint8List payload) async {
    final ctrl = _controlStream;
    if (_closed || ctrl == null || ctrl.isClosed) return;
    await ctrl.write(payload);
  }

  Future<void> sendKeycode({
    required int keycode,
    int action = ScrcpyInputAction.down,
    int repeat = 0,
    int metaState = 0,
  }) =>
      _sendControl(
        ScrcpyControlEncoder.injectKeycode(
          action: action,
          keycode: keycode,
          repeat: repeat,
          metaState: metaState,
        ),
      );

  Future<void> pressKey(int keycode) async {
    await sendKeycode(keycode: keycode, action: ScrcpyInputAction.down);
    await sendKeycode(keycode: keycode, action: ScrcpyInputAction.up);
  }

  Future<void> sendText(String text) =>
      _sendControl(ScrcpyControlEncoder.injectText(text));

  Future<void> sendTouch({
    required int action,
    required int pointerId,
    required int x,
    required int y,
    required int screenWidth,
    required int screenHeight,
    double pressure = 1.0,
    int actionButton = 1,
    int buttons = 1,
  }) =>
      _sendControl(
        ScrcpyControlEncoder.injectTouch(
          action: action,
          pointerId: pointerId,
          x: x,
          y: y,
          screenWidth: screenWidth,
          screenHeight: screenHeight,
          pressure: pressure,
          actionButton: actionButton,
          buttons: buttons,
        ),
      );

  Future<void> sendScroll({
    required int x,
    required int y,
    required int screenWidth,
    required int screenHeight,
    required double horizontalScroll,
    required double verticalScroll,
  }) =>
      _sendControl(
        ScrcpyControlEncoder.injectScroll(
          x: x,
          y: y,
          screenWidth: screenWidth,
          screenHeight: screenHeight,
          horizontalScroll: horizontalScroll,
          verticalScroll: verticalScroll,
        ),
      );

  Future<void> backOrScreenOn({required int action}) =>
      _sendControl(ScrcpyControlEncoder.backOrScreenOn(action: action));

  Future<void> setDisplayPower({required bool on}) =>
      _sendControl(ScrcpyControlEncoder.setDisplayPower(on: on));

  Future<void> setClipboard(String text, {int sequence = 1, bool paste = false}) =>
      _sendControl(
        ScrcpyControlEncoder.setClipboard(text, sequence: sequence, paste: paste),
      );

  Future<void> getClipboard({int copyKey = ScrcpyCopyKey.none}) =>
      _sendControl(ScrcpyControlEncoder.getClipboard(copyKey: copyKey));

  Future<void> rotateDevice() =>
      _sendControl(ScrcpyControlEncoder.rotateDevice());

  Future<void> resetVideo() => _sendControl(ScrcpyControlEncoder.resetVideo());

  Future<void> expandNotificationPanel() =>
      _sendControl(ScrcpyControlEncoder.expandNotificationPanel());

  Future<void> expandSettingsPanel() =>
      _sendControl(ScrcpyControlEncoder.expandSettingsPanel());

  Future<void> collapsePanels() =>
      _sendControl(ScrcpyControlEncoder.collapsePanels());

  void _emitLog(String text) {
    for (final line in text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty && !_logController.isClosed) {
        _logController.add(trimmed);
      }
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _controlSub?.cancel();
    await _shellSub.cancel();
    await _controlStream?.close();
    await _videoStream.close();
    await _shellStream.close();
    if (!_logController.isClosed) await _logController.close();
    if (!_deviceMessageController.isClosed) {
      await _deviceMessageController.close();
    }
  }
}
