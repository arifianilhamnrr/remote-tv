import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'adb_key_pair.dart';
import 'adb_protocol.dart';
import 'adb_stream.dart';
import 'adb_sync.dart';

/// Parsed metadata from the Android device's `CNXN` banner.
final class AdbDeviceInfo {
  const AdbDeviceInfo({
    required this.rawBanner,
    this.product,
    this.model,
    this.device,
    this.features = const <String>{},
  });

  factory AdbDeviceInfo.parse(String banner) {
    // Format: "device::ro.product.name=foo;ro.product.model=bar;features=shell_v2,cmd"
    final parts = banner.split('::');
    final props = <String, String>{};
    if (parts.length > 1) {
      for (final entry in parts[1].split(';')) {
        final idx = entry.indexOf('=');
        if (idx > 0) {
          props[entry.substring(0, idx)] = entry.substring(idx + 1);
        }
      }
    }
    final featuresStr = props['features'] ?? '';
    final features = featuresStr
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    return AdbDeviceInfo(
      rawBanner: banner,
      product: props['ro.product.name'],
      model: props['ro.product.model'],
      device: props['ro.product.device'],
      features: features,
    );
  }

  final String rawBanner;
  final String? product;
  final String? model;
  final String? device;
  final Set<String> features;

  bool get supportsShellV2 => features.contains('shell_v2');
}

/// Output of a completed shell command.
final class AdbShellResult {
  const AdbShellResult({
    required this.stdout,
    required this.stderr,
    required this.exitCode,
  });

  final String stdout;
  final String stderr;
  final int exitCode;
}

/// Exception thrown when ADB authentication or transport fails.
final class AdbException implements Exception {
  const AdbException(this.message);
  final String message;

  @override
  String toString() => 'AdbException: $message';
}

/// Pure Dart ADB over TCP/Wi-Fi connection and stream multiplexer.
final class AdbConnection {
  AdbConnection._(this._socket, this._keyPair) {
    _socketSub = _socket.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: true,
    );
  }

  final Socket _socket;
  final AdbKeyPair _keyPair;
  late final StreamSubscription<Uint8List> _socketSub;
  final AdbPacketDecoder _decoder = AdbPacketDecoder();

  final Map<int, AdbStream> _streams = <int, AdbStream>{};
  int _nextLocalId = 1;
  int _maxPayload = 4096;
  bool _skipOutgoingChecksum = false;
  bool _closed = false;
  Future<void> _writeQueue = Future<void>.value();

  Completer<AdbDeviceInfo>? _connectCompleter;
  void Function()? _onAwaitingAuth;
  bool _triedSignature = false;
  late final AdbDeviceInfo deviceInfo;

  final StreamController<void> _closedController =
      StreamController<void>.broadcast();

  Stream<void> get onClosed => _closedController.stream;
  bool get isClosed => _closed;
  int get maxPayload => _maxPayload;

  /// Connects to an `adbd` TCP endpoint (`host:port`) and completes RSA auth.
  static Future<AdbConnection> connect(
    String host, {
    int port = AdbConstants.defaultPort,
    required AdbKeyPair keyPair,
    Duration connectTimeout = const Duration(seconds: 8),
    Duration authTimeout = const Duration(seconds: 60),
    void Function()? onAwaitingAuthorization,
  }) async {
    final socket = await Socket.connect(host, port, timeout: connectTimeout);
    socket.setOption(SocketOption.tcpNoDelay, true);
    final conn = AdbConnection._(socket, keyPair);
    await conn._handshake(
      timeout: authTimeout,
      onAwaitingAuthorization: onAwaitingAuthorization,
    );
    return conn;
  }

  Future<void> _handshake({
    required Duration timeout,
    void Function()? onAwaitingAuthorization,
  }) async {
    final completer = Completer<AdbDeviceInfo>();
    _connectCompleter = completer;
    _onAwaitingAuth = onAwaitingAuthorization;

    await _sendPacket(
      AdbPacket(
        command: AdbCommand.cnxn,
        arg0: AdbConstants.versionSkipChecksum,
        arg1: AdbConstants.defaultMaxData,
        data: Uint8List.fromList(utf8.encode('${AdbConstants.defaultBanner}\x00')),
      ),
    );

    try {
      deviceInfo = await completer.future.timeout(
        timeout,
        onTimeout: () => throw const AdbException(
          'ADB authorization timed out. Confirm "Allow USB debugging" on the TV.',
        ),
      );
    } catch (e) {
      await close();
      rethrow;
    } finally {
      _connectCompleter = null;
      _onAwaitingAuth = null;
    }
  }

  /// Opens a raw multiplexed ADB stream for [destination] (e.g. `localabstract:scrcpy_...`).
  Future<AdbStream> openRaw(
    String destination, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (_closed) throw const AdbException('ADB connection is closed');
    final localId = _nextLocalId++;
    late final AdbStream stream;
    stream = AdbStream(
      localId: localId,
      onWrite: (data) => _writeStreamData(stream, data),
      onClose: () => _closeStream(stream),
    );
    _streams[localId] = stream;

    await _sendPacket(
      AdbPacket(
        command: AdbCommand.open,
        arg0: localId,
        arg1: 0,
        data: Uint8List.fromList(utf8.encode('$destination\x00')),
      ),
    );

    await stream.opened.timeout(
      timeout,
      onTimeout: () {
        _streams.remove(localId);
        throw AdbException('Timed out opening ADB stream: $destination');
      },
    );
    return stream;
  }

  /// Opens an `adb sync:` client for pushing/pulling files.
  Future<AdbSyncClient> openSync() async {
    final stream = await openRaw('sync:');
    return AdbSyncClient(stream);
  }

  /// Executes a shell command and returns stdout, stderr, and exit code.
  Future<AdbShellResult> shell(
    String command, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (deviceInfo.supportsShellV2) {
      return _shellV2(command, timeout: timeout);
    }
    return _shellLegacy(command, timeout: timeout);
  }

  Future<AdbShellResult> _shellV2(
    String command, {
    required Duration timeout,
  }) async {
    final stream = await openRaw('shell,v2,raw:$command');
    final decoder = ShellV2Decoder();
    final stdoutBuf = BytesBuilder(copy: false);
    final stderrBuf = BytesBuilder(copy: false);
    var exitCode = 0;

    await for (final chunk in stream.stream.timeout(timeout)) {
      for (final pkt in decoder.add(chunk)) {
        switch (pkt.id) {
          case ShellV2PacketId.stdout:
            stdoutBuf.add(pkt.payload);
          case ShellV2PacketId.stderr:
            stderrBuf.add(pkt.payload);
          case ShellV2PacketId.exit:
            if (pkt.payload.isNotEmpty) {
              exitCode = pkt.payload[0];
            }
        }
      }
    }

    return AdbShellResult(
      stdout: utf8.decode(stdoutBuf.toBytes(), allowMalformed: true),
      stderr: utf8.decode(stderrBuf.toBytes(), allowMalformed: true),
      exitCode: exitCode,
    );
  }

  Future<AdbShellResult> _shellLegacy(
    String command, {
    required Duration timeout,
  }) async {
    final stream = await openRaw('shell:$command');
    final buf = BytesBuilder(copy: false);
    await for (final chunk in stream.stream.timeout(timeout)) {
      buf.add(chunk);
    }
    return AdbShellResult(
      stdout: utf8.decode(buf.toBytes(), allowMalformed: true),
      stderr: '',
      exitCode: 0,
    );
  }

  /// Streams APK installation using `exec:cmd package install -S <size>`.
  Future<String> installApk(
    Uint8List apkBytes, {
    void Function(int sent, int total)? onProgress,
  }) async {
    final stream = await openRaw('exec:cmd package install -S ${apkBytes.length}');
    const chunkSize = 65536;
    var offset = 0;
    while (offset < apkBytes.length) {
      final end = (offset + chunkSize < apkBytes.length)
          ? offset + chunkSize
          : apkBytes.length;
      await stream.write(Uint8List.sublistView(apkBytes, offset, end));
      offset = end;
      onProgress?.call(offset, apkBytes.length);
    }
    final out = BytesBuilder(copy: false);
    await for (final chunk in stream.stream) {
      out.add(chunk);
    }
    return utf8.decode(out.toBytes(), allowMalformed: true).trim();
  }

  Future<void> _writeStreamData(AdbStream stream, Uint8List data) async {
    final remoteId = stream.remoteId;
    if (remoteId == null || stream.isClosed || _closed) {
      throw const AdbException('Stream is not open');
    }
    var offset = 0;
    while (offset < data.length) {
      final end = (offset + _maxPayload < data.length)
          ? offset + _maxPayload
          : data.length;
      final slice = Uint8List.sublistView(data, offset, end);
      final ack = stream.prepareAck();
      await _sendPacket(
        AdbPacket(
          command: AdbCommand.wrte,
          arg0: stream.localId,
          arg1: remoteId,
          data: slice,
        ),
      );
      await ack.future;
      offset = end;
    }
  }

  Future<void> _closeStream(AdbStream stream) async {
    final remoteId = stream.remoteId ?? 0;
    _streams.remove(stream.localId);
    if (_closed) return;
    try {
      await _sendPacket(
        AdbPacket(
          command: AdbCommand.clse,
          arg0: stream.localId,
          arg1: remoteId,
        ),
      );
    } catch (_) {
      // Ignore write failures during teardown.
    }
  }

  Future<void> _sendPacket(AdbPacket packet) {
    final bytes = packet.encode(includeChecksum: !_skipOutgoingChecksum);
    final future = _writeQueue.then((_) async {
      if (_closed) return;
      _socket.add(bytes);
      await _socket.flush();
    });
    _writeQueue = future.catchError((Object _) {});
    return future;
  }

  void _onData(Uint8List chunk) {
    List<AdbPacket> packets;
    try {
      packets = _decoder.add(chunk);
    } catch (e) {
      _failHandshake(e);
      unawaited(close());
      return;
    }

    for (final pkt in packets) {
      _handlePacket(pkt);
    }
  }

  void _handlePacket(AdbPacket pkt) {
    switch (pkt.command) {
      case AdbCommand.cnxn:
        final peerVersion = pkt.arg0;
        final peerMaxData = pkt.arg1;
        _maxPayload = peerMaxData.clamp(4096, AdbConstants.defaultMaxData);
        _skipOutgoingChecksum = peerVersion >= AdbConstants.versionSkipChecksum;
        var banner = utf8.decode(pkt.data, allowMalformed: true);
        if (banner.endsWith('\x00')) {
          banner = banner.substring(0, banner.length - 1);
        }
        final info = AdbDeviceInfo.parse(banner);
        final completer = _connectCompleter;
        if (completer != null && !completer.isCompleted) {
          completer.complete(info);
        }
      case AdbCommand.auth:
        if (pkt.arg0 == AdbAuthType.token) {
          if (!_triedSignature) {
            _triedSignature = true;
            final sig = _keyPair.signToken(pkt.data);
            unawaited(
              _sendPacket(
                AdbPacket(
                  command: AdbCommand.auth,
                  arg0: AdbAuthType.signature,
                  arg1: 0,
                  data: sig,
                ),
              ),
            );
          } else {
            _onAwaitingAuth?.call();
            final pub = _keyPair.encodeAndroidPublicKey();
            unawaited(
              _sendPacket(
                AdbPacket(
                  command: AdbCommand.auth,
                  arg0: AdbAuthType.rsaPublicKey,
                  arg1: 0,
                  data: pub,
                ),
              ),
            );
          }
        }
      case AdbCommand.okay:
        final localId = pkt.arg1;
        final remoteId = pkt.arg0;
        final stream = _streams[localId];
        if (stream != null) {
          if (stream.remoteId == null) {
            stream.markOpened(remoteId);
          } else {
            stream.notifyAck();
          }
        }
      case AdbCommand.wrte:
        final localId = pkt.arg1;
        final remoteId = pkt.arg0;
        final stream = _streams[localId];
        if (stream != null) {
          stream.addIncoming(pkt.data);
          unawaited(
            _sendPacket(
              AdbPacket(
                command: AdbCommand.okay,
                arg0: localId,
                arg1: remoteId,
              ),
            ),
          );
        }
      case AdbCommand.clse:
        final localId = pkt.arg1;
        final stream = _streams.remove(localId);
        if (stream != null) {
          if (stream.remoteId == null) {
            stream.markOpenFailed(const AdbException('Remote rejected OPEN'));
          } else {
            stream.markClosed();
          }
        }
    }
  }

  void _failHandshake(Object error) {
    final completer = _connectCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(error);
    }
  }

  void _onError(Object error) {
    _failHandshake(error);
    for (final stream in _streams.values.toList()) {
      stream.markClosed(error);
    }
    _streams.clear();
    unawaited(close());
  }

  void _onDone() {
    _failHandshake(const AdbException('ADB socket closed during handshake'));
    unawaited(close());
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final stream in _streams.values.toList()) {
      stream.markClosed();
    }
    _streams.clear();
    await _socketSub.cancel();
    await _socket.close();
    if (!_closedController.isClosed) {
      _closedController.add(null);
      await _closedController.close();
    }
  }
}
