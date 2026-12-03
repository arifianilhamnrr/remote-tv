import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'atv_certificate.dart';
import 'atv_proto.dart';

/// Exception thrown during Android TV Remote v2 pairing.
final class AtvPairingException implements Exception {
  const AtvPairingException(this.message);
  final String message;

  @override
  String toString() => 'AtvPairingException: $message';
}

/// Interactive Polo TLS pairing session with an Android TV (`port 6467`).
final class AtvPairingClient {
  AtvPairingClient._(this._socket, this._identity, this._serverCertDer) {
    _sub = _socket.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: true,
    );
  }

  static const int defaultPort = 6467;

  final SecureSocket _socket;
  final AtvIdentity _identity;
  final Uint8List _serverCertDer;
  final VarintFrameDecoder _framer = VarintFrameDecoder();
  late final StreamSubscription<Uint8List> _sub;

  Completer<String?>? _startedCompleter;
  Completer<void>? _finishedCompleter;
  String? _serverName;
  bool _closed = false;

  String? get serverName => _serverName;

  /// Connects over TLS to [host]:[port] and initiates pairing until the TV
  /// displays the 6-character hex PIN. Returns the TV's reported server name.
  static Future<(AtvPairingClient client, String? serverName)> start(
    String host, {
    int port = defaultPort,
    String clientName = 'Remote TV',
    required AtvIdentity identity,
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

    final peerDer = socket.peerCertificate?.der;
    if (peerDer == null || peerDer.isEmpty) {
      await socket.close();
      throw const AtvPairingException('Server did not present a TLS certificate');
    }

    final client = AtvPairingClient._(socket, identity, peerDer);
    final serverName = await client._beginHandshake(clientName, timeout);
    return (client, serverName);
  }

  Future<String?> _beginHandshake(String clientName, Duration timeout) async {
    final completer = Completer<String?>();
    _startedCompleter = completer;

    final req = PoloOuterMessage(
      pairingRequest: PoloPairingRequest(
        serviceName: 'atvremote',
        clientName: clientName,
      ),
    );
    _send(req);

    try {
      return await completer.future.timeout(
        timeout,
        onTimeout: () => throw const AtvPairingException(
          'Timed out waiting for TV pairing prompt',
        ),
      );
    } catch (_) {
      await close();
      rethrow;
    } finally {
      _startedCompleter = null;
    }
  }

  /// Validates [pinHex] locally and sends the Polo secret to complete pairing.
  Future<void> submitPin(
    String pinHex, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (_closed) throw const AtvPairingException('Pairing connection is closed');
    final secret = AtvIdentity.computePairingSecret(
      clientIdentity: _identity,
      serverCertDer: _serverCertDer,
      pinHex: pinHex,
    );

    final completer = Completer<void>();
    _finishedCompleter = completer;
    _send(PoloOuterMessage(secret: secret));

    try {
      await completer.future.timeout(
        timeout,
        onTimeout: () => throw const AtvPairingException(
          'Timed out waiting for TV pairing confirmation',
        ),
      );
    } finally {
      _finishedCompleter = null;
      await close();
    }
  }

  void _send(PoloOuterMessage msg) {
    if (_closed) return;
    _socket.add(VarintFrameDecoder.frame(msg.encode()));
  }

  void _onData(Uint8List chunk) {
    List<Uint8List> frames;
    try {
      frames = _framer.add(chunk);
    } catch (e) {
      _failPending(AtvPairingException('Invalid pairing frame: $e'));
      return;
    }

    for (final raw in frames) {
      final msg = PoloOuterMessage.decode(raw);
      if (msg.status != PoloStatus.ok) {
        _failPending(
          AtvPairingException('TV rejected pairing with status ${msg.status}'),
        );
        return;
      }

      if (msg.pairingRequestAck != null) {
        _serverName = msg.pairingRequestAck!.serverName;
        _send(
          PoloOuterMessage(
            options: const PoloOptions(
              preferredRole: PoloRoleType.input,
              inputEncodings: [
                PoloEncoding(
                  type: PoloEncodingType.hexadecimal,
                  symbolLength: 6,
                ),
              ],
            ),
          ),
        );
      } else if (msg.options != null) {
        _send(
          PoloOuterMessage(
            configuration: const PoloConfiguration(
              clientRole: PoloRoleType.input,
              encoding: PoloEncoding(
                type: PoloEncodingType.hexadecimal,
                symbolLength: 6,
              ),
            ),
          ),
        );
      } else if (msg.hasConfigurationAck) {
        final c = _startedCompleter;
        if (c != null && !c.isCompleted) {
          c.complete(_serverName);
        }
      } else if (msg.secretAck != null) {
        final c = _finishedCompleter;
        if (c != null && !c.isCompleted) {
          c.complete();
        }
      }
    }
  }

  void _failPending(Object error) {
    final s = _startedCompleter;
    if (s != null && !s.isCompleted) s.completeError(error);
    final f = _finishedCompleter;
    if (f != null && !f.isCompleted) f.completeError(error);
  }

  void _onError(Object error) {
    _failPending(AtvPairingException('Pairing socket error: $error'));
    unawaited(close());
  }

  void _onDone() {
    _failPending(const AtvPairingException('Pairing connection closed by TV'));
    unawaited(close());
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _sub.cancel();
    await _socket.close();
  }
}
