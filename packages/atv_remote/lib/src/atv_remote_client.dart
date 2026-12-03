import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'atv_certificate.dart';
import 'atv_proto.dart';

/// Connection status of an [AtvRemoteClient] session.
enum AtvConnectionStatus {
  connecting,
  connected,
  disconnected,
}

/// Active Android TV Remote Protocol v2 session (`port 6466`).
final class AtvRemoteClient {
  AtvRemoteClient._(
    this._socket, {
    required int requestedFeatures,
  }) : _activeFeatures = requestedFeatures {
    _sub = _socket.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: true,
    );
    _resetIdleWatchdog();
  }

  static const int defaultPort = 6466;
  static const Duration _idleTimeout = Duration(seconds: 16);

  final SecureSocket _socket;
  final VarintFrameDecoder _framer = VarintFrameDecoder();
  late final StreamSubscription<Uint8List> _sub;

  int _activeFeatures;
  int _imeCounter = 0;
  int _imeFieldCounter = 0;
  bool _hasImeCounter = false;
  bool _hasImeFieldCounter = false;

  AtvDeviceInfo? _deviceInfo;
  bool _isOn = false;
  String _currentApp = '';
  AtvVolumeInfo? _volumeInfo;
  bool _closed = false;

  Timer? _idleTimer;
  Completer<void>? _readyCompleter;

  final StreamController<AtvConnectionStatus> _statusController =
      StreamController<AtvConnectionStatus>.broadcast();
  final StreamController<bool> _powerController =
      StreamController<bool>.broadcast();
  final StreamController<String> _currentAppController =
      StreamController<String>.broadcast();
  final StreamController<AtvVolumeInfo> _volumeController =
      StreamController<AtvVolumeInfo>.broadcast();
  final StreamController<AtvImeState> _imeController =
      StreamController<AtvImeState>.broadcast();

  AtvDeviceInfo? get deviceInfo => _deviceInfo;
  bool get isOn => _isOn;
  String get currentApp => _currentApp;
  AtvVolumeInfo? get volumeInfo => _volumeInfo;
  bool get isClosed => _closed;

  Stream<AtvConnectionStatus> get statusStream => _statusController.stream;
  Stream<bool> get powerStream => _powerController.stream;
  Stream<String> get currentAppStream => _currentAppController.stream;
  Stream<AtvVolumeInfo> get volumeStream => _volumeController.stream;
  Stream<AtvImeState> get imeStream => _imeController.stream;

  /// Connects over mutual TLS to [host]:[port] and waits for `remote_start`.
  static Future<AtvRemoteClient> connect(
    String host, {
    int port = defaultPort,
    required AtvIdentity identity,
    bool enableIme = true,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final context = SecurityContext(withTrustedRoots: false)
      ..useCertificateChainBytes(utf8.encode(identity.certPem))
      ..usePrivateKeyBytes(utf8.encode(identity.keyPem));

    final socket = await SecureSocket.connect(
      host,
      port,
      context: context,
      onBadCertificate: (_) => true,
      timeout: timeout,
    );
    socket.setOption(SocketOption.tcpNoDelay, true);

    final features = AtvFeature.ping |
        AtvFeature.key |
        AtvFeature.power |
        AtvFeature.volume |
        AtvFeature.appLink |
        (enableIme ? AtvFeature.ime : 0);

    final client = AtvRemoteClient._(socket, requestedFeatures: features);
    await client._awaitReady(timeout);
    return client;
  }

  Future<void> _awaitReady(Duration timeout) async {
    final completer = Completer<void>();
    _readyCompleter = completer;
    try {
      await completer.future.timeout(
        timeout,
        onTimeout: () => throw TimeoutException(
          'Android TV did not complete remote handshake within $timeout',
        ),
      );
      _statusController.add(AtvConnectionStatus.connected);
    } catch (_) {
      await close();
      rethrow;
    } finally {
      _readyCompleter = null;
    }
  }

  /// Sends an Android `KEYCODE_*` command (`short`, `startLong`, `endLong`).
  void sendKey(
    int keyCode, {
    int direction = AtvKeyDirection.short,
  }) {
    _ensureOpen();
    _resetIdleWatchdog();
    _sendRaw(RemoteMessageCodec.encodeKeyInject(keyCode, direction: direction));
  }

  /// Injects text into the focused Android TV field via IME batch edit.
  void sendText(String text) {
    _ensureOpen();
    if (text.isEmpty) return;
    _resetIdleWatchdog();
    _sendRaw(
      RemoteMessageCodec.encodeImeBatchEdit(
        imeCounter: _imeCounter,
        fieldCounter: _imeFieldCounter,
        text: text,
      ),
    );
  }

  /// Opens an application or deep link URI on the TV (e.g. `https://www.youtube.com`).
  void launchApp(String appLink) {
    _ensureOpen();
    _resetIdleWatchdog();
    _sendRaw(RemoteMessageCodec.encodeAppLinkLaunch(appLink));
  }

  void _ensureOpen() {
    if (_closed) {
      throw StateError('AtvRemoteClient is closed');
    }
  }

  void _sendRaw(Uint8List payload) {
    if (_closed) return;
    _socket.add(VarintFrameDecoder.frame(payload));
  }

  void _onData(Uint8List chunk) {
    _resetIdleWatchdog();
    final frames = _framer.add(chunk);
    for (final raw in frames) {
      final msg = RemoteMessageCodec.decode(raw);
      if (msg.configure != null) {
        final cfg = msg.configure!;
        _deviceInfo = cfg.deviceInfo;
        _activeFeatures &= cfg.featuresMask;
        _sendRaw(
          RemoteMessageCodec.encodeConfigure(
            AtvConfigure(
              featuresMask: _activeFeatures,
              deviceInfo: const AtvDeviceInfo(
                unknown1: 1,
                unknown2: '1',
                packageName: 'atvremote',
                appVersion: '1.0.0',
              ),
            ),
          ),
        );
      } else if (msg.setActive != null) {
        _sendRaw(RemoteMessageCodec.encodeSetActive(_activeFeatures));
      } else if (msg.pingVal1 != null) {
        _sendRaw(RemoteMessageCodec.encodePingResponse(msg.pingVal1!));
      } else if (msg.volume != null) {
        _volumeInfo = msg.volume;
        if (!_volumeController.isClosed) _volumeController.add(msg.volume!);
      } else if (msg.started != null) {
        _isOn = msg.started!;
        if (!_powerController.isClosed) _powerController.add(_isOn);
        final ready = _readyCompleter;
        if (ready != null && !ready.isCompleted) {
          ready.complete();
        }
      } else if (msg.ime != null) {
        final ime = msg.ime!;
        if (ime.appPackage.isNotEmpty) {
          _currentApp = ime.appPackage;
          if (!_currentAppController.isClosed) {
            _currentAppController.add(_currentApp);
          }
        }
        if (ime.imeCounter != 0) {
          _imeCounter = ime.imeCounter;
          _hasImeCounter = true;
        } else if (!_hasImeCounter) {
          _imeCounter = ime.imeCounter;
        }
        if (ime.fieldCounter != 0 || ime.showKeyboard) {
          _imeFieldCounter = ime.fieldCounter;
          _hasImeFieldCounter = true;
        } else if (!_hasImeFieldCounter) {
          _imeFieldCounter = ime.fieldCounter;
        }
        if (!_imeController.isClosed) _imeController.add(ime);
      }
    }
  }

  void _resetIdleWatchdog() {
    _idleTimer?.cancel();
    if (_closed) return;
    _idleTimer = Timer(_idleTimeout, () {
      unawaited(close());
    });
  }

  void _onError(Object error) {
    final ready = _readyCompleter;
    if (ready != null && !ready.isCompleted) ready.completeError(error);
    unawaited(close());
  }

  void _onDone() {
    final ready = _readyCompleter;
    if (ready != null && !ready.isCompleted) {
      ready.completeError(StateError('TV closed remote connection'));
    }
    unawaited(close());
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _idleTimer?.cancel();
    await _sub.cancel();
    await _socket.close();
    if (!_statusController.isClosed) {
      _statusController.add(AtvConnectionStatus.disconnected);
      await _statusController.close();
    }
    if (!_powerController.isClosed) await _powerController.close();
    if (!_currentAppController.isClosed) await _currentAppController.close();
    if (!_volumeController.isClosed) await _volumeController.close();
    if (!_imeController.isClosed) await _imeController.close();
  }
}
