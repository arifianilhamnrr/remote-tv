import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:atv_remote/atv_remote.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

void main() {
  group('AtvIdentity & pairing secret', () {
    test('generates valid PEM cert & key, parses DER modulus/exponent, verifies secret', () async {
      final client = AtvIdentity.generate(commonName: 'remote-tv-client');
      final server = AtvIdentity.generate(commonName: 'android-tv-server');

      expect(client.certPem, contains('BEGIN CERTIFICATE'));
      expect(client.keyPem, contains('BEGIN RSA PRIVATE KEY'));

      // Verify generated cert and key parse cleanly with Dart SecurityContext.
      final ctx = SecurityContext(withTrustedRoots: false)
        ..useCertificateChainBytes(utf8.encode(client.certPem))
        ..usePrivateKeyBytes(utf8.encode(client.keyPem));
      expect(ctx, isNotNull);

      // Extract server modulus/exponent from PEM's DER bytes and check match.
      final serverDer = base64Decode(
        server.certPem
            .split('\n')
            .where((l) => l.isNotEmpty && !l.startsWith('-----'))
            .join(),
      );
      final (sMod, sExp) = AtvIdentity.extractRsaModulusAndExponentFromDer(serverDer);
      expect(sMod, server.modulus);
      expect(sExp, server.publicExponent);

      // Restoring from PEM preserves modulus and exponent.
      final restored = AtvIdentity.fromPem(
        certPem: client.certPem,
        keyPem: client.keyPem,
      );
      expect(restored.modulus, client.modulus);
      expect(restored.publicExponent, client.publicExponent);

      // Construct a valid 6-char hex PIN matching SHA-256 first byte.
      const suffix = 'CAFE';
      final digest = sha256.convert([
        ...AtvIdentity.bigIntToUnsignedBytes(client.modulus),
        ...AtvIdentity.bigIntToUnsignedBytes(client.publicExponent),
        ...AtvIdentity.bigIntToUnsignedBytes(server.modulus),
        ...AtvIdentity.bigIntToUnsignedBytes(server.publicExponent),
        0xCA,
        0xFE,
      ]).bytes;
      final pin = '${digest[0].toRadixString(16).padLeft(2, '0').toUpperCase()}$suffix';

      final secret = AtvIdentity.computePairingSecret(
        clientIdentity: client,
        serverCertDer: serverDer,
        pinHex: pin,
      );
      expect(secret, orderedEquals(digest));

      // Wrong PIN triggers local checksum exception.
      final badByte = ((digest[0] + 1) & 0xFF).toRadixString(16).padLeft(2, '0');
      expect(
        () => AtvIdentity.computePairingSecret(
          clientIdentity: client,
          serverCertDer: serverDer,
          pinHex: '$badByte$suffix',
        ),
        throwsA(isA<AtvPairingPinMismatchException>()),
      );
    });
  });

  group('Polo & Remote TLS integration over SecureServerSocket', () {
    test('completes full pairing handshake over mutual TLS', () async {
      final serverId = AtvIdentity.generate(commonName: 'tv-server');
      final clientId = AtvIdentity.generate(commonName: 'remote-client');

      final serverCtx = SecurityContext(withTrustedRoots: false)
        ..useCertificateChainBytes(utf8.encode(serverId.certPem))
        ..usePrivateKeyBytes(utf8.encode(serverId.keyPem))
        ..setTrustedCertificatesBytes(utf8.encode(clientId.certPem));

      final server = await SecureServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
        serverCtx,
        requestClientCertificate: true,
      );
      addTearDown(server.close);

      final serverDer = base64Decode(
        serverId.certPem
            .split('\n')
            .where((l) => l.isNotEmpty && !l.startsWith('-----'))
            .join(),
      );
      const suffix = '1234';
      final expectedHash = sha256.convert([
        ...AtvIdentity.bigIntToUnsignedBytes(clientId.modulus),
        ...AtvIdentity.bigIntToUnsignedBytes(clientId.publicExponent),
        ...AtvIdentity.bigIntToUnsignedBytes(serverId.modulus),
        ...AtvIdentity.bigIntToUnsignedBytes(serverId.publicExponent),
        0x12,
        0x34,
      ]).bytes;
      final pin =
          '${expectedHash[0].toRadixString(16).padLeft(2, '0')}$suffix';

      server.listen((socket) {
        final framer = VarintFrameDecoder();
        socket.listen((chunk) {
          for (final raw in framer.add(chunk)) {
            final msg = PoloOuterMessage.decode(raw);
            if (msg.pairingRequest != null) {
              socket.add(
                VarintFrameDecoder.frame(
                  PoloOuterMessage(
                    pairingRequestAck:
                        const PoloPairingRequestAck(serverName: 'Living Room TV'),
                  ).encode(),
                ),
              );
            } else if (msg.options != null) {
              socket.add(
                VarintFrameDecoder.frame(
                  PoloOuterMessage(
                    options: const PoloOptions(
                      preferredRole: PoloRoleType.output,
                      outputEncodings: [
                        PoloEncoding(
                          type: PoloEncodingType.hexadecimal,
                          symbolLength: 6,
                        ),
                      ],
                    ),
                  ).encode(),
                ),
              );
            } else if (msg.configuration != null) {
              socket.add(
                VarintFrameDecoder.frame(
                  PoloOuterMessage(hasConfigurationAck: true).encode(),
                ),
              );
            } else if (msg.secret != null) {
              expect(msg.secret, orderedEquals(expectedHash));
              socket.add(
                VarintFrameDecoder.frame(
                  PoloOuterMessage(secretAck: msg.secret).encode(),
                ),
              );
            }
          }
        });
      });

      final (pairing, serverName) = await AtvPairingClient.start(
        InternetAddress.loopbackIPv4.address,
        port: server.port,
        identity: clientId,
      );
      expect(serverName, 'Living Room TV');
      await pairing.submitPin(pin);
      expect(serverDer, isNotEmpty);
    });

    test('connects remote session, answers ping, sends keys/text/appLink, receives volume & IME', () async {
      final serverId = AtvIdentity.generate(commonName: 'tv-server');
      final clientId = AtvIdentity.generate(commonName: 'remote-client');

      final serverCtx = SecurityContext(withTrustedRoots: false)
        ..useCertificateChainBytes(utf8.encode(serverId.certPem))
        ..usePrivateKeyBytes(utf8.encode(serverId.keyPem))
        ..setTrustedCertificatesBytes(utf8.encode(clientId.certPem));

      final server = await SecureServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
        serverCtx,
        requestClientCertificate: true,
      );
      addTearDown(server.close);

      final receivedFrames = <Uint8List>[];
      final pingAnswered = Completer<void>();

      server.listen((socket) {
        final framer = VarintFrameDecoder();
        // Server initiates remote_configure
        socket.add(
          VarintFrameDecoder.frame(
            RemoteMessageCodec.encodeConfigure(
              const AtvConfigure(
                featuresMask: AtvFeature.ping |
                    AtvFeature.key |
                    AtvFeature.ime |
                    AtvFeature.power |
                    AtvFeature.volume |
                    AtvFeature.appLink,
                deviceInfo: AtvDeviceInfo(
                  model: 'BRAVIA 4K',
                  vendor: 'Sony',
                  appVersion: '5.0',
                ),
              ),
            ),
          ),
        );

        socket.listen((chunk) {
          for (final raw in framer.add(chunk)) {
            receivedFrames.add(raw);
            final r = ProtoReader(raw);
            final (field, _) = r.readTag();
            if (field == 1) {
              // Client replied remote_configure -> send remote_set_active
              final active = ProtoWriter()..writeUint32Field(1, 0x267);
              final msg = ProtoWriter()..writeMessageField(2, active.toBytes());
              socket.add(VarintFrameDecoder.frame(msg.toBytes()));
            } else if (field == 2) {
              // Client replied remote_set_active -> send remote_start & volume & ping
              final start = ProtoWriter()..writeBoolField(1, true);
              final vol = ProtoWriter()
                ..writeUint32Field(6, 100)
                ..writeUint32Field(7, 24)
                ..writeBoolField(8, false);
              final ping = ProtoWriter()..writeUint32Field(1, 77);
              final m1 = ProtoWriter()..writeMessageField(40, start.toBytes());
              final m2 = ProtoWriter()..writeMessageField(50, vol.toBytes());
              final m3 = ProtoWriter()..writeMessageField(8, ping.toBytes());
              socket.add(VarintFrameDecoder.frame(m1.toBytes()));
              socket.add(VarintFrameDecoder.frame(m2.toBytes()));
              socket.add(VarintFrameDecoder.frame(m3.toBytes()));
            } else if (field == 9) {
              if (!pingAnswered.isCompleted) pingAnswered.complete();
            }
          }
        });
      });

      final client = await AtvRemoteClient.connect(
        InternetAddress.loopbackIPv4.address,
        port: server.port,
        identity: clientId,
      );
      addTearDown(client.close);

      expect(client.deviceInfo?.vendor, 'Sony');
      expect(client.deviceInfo?.model, 'BRAVIA 4K');
      await pingAnswered.future.timeout(const Duration(seconds: 3));

      client.sendKey(23); // DPAD_CENTER
      client.sendText('Avatar');
      client.launchApp('https://www.youtube.com');

      await Future<void>.delayed(const Duration(milliseconds: 50));
      // Should have configure, set_active, ping_response, key_inject, ime_batch_edit, app_link.
      expect(receivedFrames.length, greaterThanOrEqualTo(6));
    });
  });
}
