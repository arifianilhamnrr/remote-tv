import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adb_dart/adb_dart.dart';
import 'package:test/test.dart';

void main() {
  group('AdbPacket & AdbPacketDecoder', () {
    test('roundtrips packet header, byte-sum checksum, and payload', () {
      final payload = Uint8List.fromList(utf8.encode('host::features=shell_v2\x00'));
      final pkt = AdbPacket(
        command: AdbCommand.cnxn,
        arg0: AdbConstants.versionSkipChecksum,
        arg1: AdbConstants.defaultMaxData,
        data: payload,
      );
      final encoded = pkt.encode();
      expect(encoded.length, 24 + payload.length);

      // Verify byte-sum checksum manually.
      final expectedSum = payload.fold<int>(0, (a, b) => (a + b) & 0xFFFFFFFF);
      expect(ByteData.sublistView(encoded, 16, 20).getUint32(0, Endian.little), expectedSum);

      // Feed byte-by-byte to test incremental framing.
      final decoder = AdbPacketDecoder();
      final decoded = <AdbPacket>[];
      for (var i = 0; i < encoded.length; i++) {
        decoded.addAll(decoder.add(Uint8List.sublistView(encoded, i, i + 1)));
      }
      expect(decoded, hasLength(1));
      expect(decoded.first.command, AdbCommand.cnxn);
      expect(decoded.first.arg0, AdbConstants.versionSkipChecksum);
      expect(decoded.first.arg1, AdbConstants.defaultMaxData);
      expect(decoded.first.data, orderedEquals(payload));
    });

    test('rejects corrupted magic', () {
      final pkt = AdbPacket(command: AdbCommand.okay, arg0: 1, arg1: 2).encode();
      pkt[20] ^= 0xFF;
      expect(() => AdbPacketDecoder().add(pkt), throwsFormatException);
    });
  });

  group('AdbKeyPair', () {
    test('generates 2048-bit key, PEM roundtrips, and Android pubkey is valid', () {
      final pair = AdbKeyPair.generate();
      expect(pair.modulus.bitLength, 2048);

      final pem = pair.toPem();
      expect(pem, contains('BEGIN RSA PRIVATE KEY'));
      final restored = AdbKeyPair.fromPem(pem);
      expect(restored.modulus, pair.modulus);
      expect(restored.privateExponent, pair.privateExponent);

      // Android RSAPublicKey struct is 524 bytes base64 + space + label + NUL.
      final androidPub = utf8.decode(pair.encodeAndroidPublicKey(label: 'test@tv'));
      expect(androidPub.endsWith(' test@tv\x00'), isTrue);
      final b64Part = androidPub.split(' ').first;
      final structBytes = base64Decode(b64Part);
      expect(structBytes.length, 524);
      final bd = ByteData.sublistView(structBytes);
      expect(bd.getUint32(0, Endian.little), 64);
      expect(bd.getUint32(520, Endian.little), 65537);

      // Verify n0inv: (n0 * n0inv + 1) mod 2^32 == 0.
      final n0 = bd.getUint32(8, Endian.little);
      final n0inv = bd.getUint32(4, Endian.little);
      expect(((n0 * n0inv) + 1) & 0xFFFFFFFF, 0);

      // Sign a 20-byte token and verify RSA raw public exponent recovers DigestInfo + token.
      final token = Uint8List.fromList(List<int>.generate(20, (i) => i + 1));
      final sig = pair.signToken(token);
      expect(sig.length, 256);

      var m = BigInt.zero;
      for (final b in sig) {
        m = (m << 8) | BigInt.from(b);
      }
      final recovered = m.modPow(pair.publicExponent, pair.modulus);
      final recBytes = Uint8List(256);
      var tmp = recovered;
      for (var i = 255; i >= 0; i--) {
        recBytes[i] = (tmp & BigInt.from(0xFF)).toInt();
        tmp >>= 8;
      }
      expect(recBytes[0], 0x00);
      expect(recBytes[1], 0x01);
      expect(recBytes.sublist(recBytes.length - 20), orderedEquals(token));
    });
  });

  group('AdbConnection integration over local TCP server', () {
    test('completes AUTH signature -> RSAPUBLICKEY, shellV2, sync push/stat, and openRaw', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      var authCount = 0;
      var sawPubKey = false;
      Uint8List? pushedFile;
      String? pushedPath;

      server.listen((client) {
        final decoder = AdbPacketDecoder();
        client.listen((chunk) {
          for (final pkt in decoder.add(chunk)) {
            if (pkt.command == AdbCommand.cnxn) {
              client.add(
                AdbPacket(
                  command: AdbCommand.auth,
                  arg0: AdbAuthType.token,
                  arg1: 0,
                  data: Uint8List.fromList(List<int>.filled(20, 0xAB)),
                ).encode(),
              );
            } else if (pkt.command == AdbCommand.auth) {
              authCount++;
              if (pkt.arg0 == AdbAuthType.signature) {
                client.add(
                  AdbPacket(
                    command: AdbCommand.auth,
                    arg0: AdbAuthType.token,
                    arg1: 0,
                    data: Uint8List.fromList(List<int>.filled(20, 0xCD)),
                  ).encode(),
                );
              } else if (pkt.arg0 == AdbAuthType.rsaPublicKey) {
                sawPubKey = true;
                client.add(
                  AdbPacket(
                    command: AdbCommand.cnxn,
                    arg0: AdbConstants.versionSkipChecksum,
                    arg1: 1024 * 1024,
                    data: Uint8List.fromList(
                      utf8.encode(
                        'device::ro.product.name=sabrina;ro.product.model=Chromecast;features=shell_v2,cmd\x00',
                      ),
                    ),
                  ).encode(),
                );
              }
            } else if (pkt.command == AdbCommand.open) {
              final dest = utf8.decode(pkt.data).replaceAll('\x00', '');
              final localId = pkt.arg0;
              final remoteId = 100 + localId;
              client.add(
                AdbPacket(command: AdbCommand.okay, arg0: remoteId, arg1: localId).encode(),
              );
              if (dest.startsWith('shell,v2,raw:')) {
                final outPkt = ShellV2Packet.encode(
                  ShellV2PacketId.stdout,
                  Uint8List.fromList(utf8.encode('hello tv\n')),
                );
                final exitPkt = ShellV2Packet.encode(
                  ShellV2PacketId.exit,
                  Uint8List.fromList([0]),
                );
                client.add(
                  AdbPacket(
                    command: AdbCommand.wrte,
                    arg0: remoteId,
                    arg1: localId,
                    data: Uint8List.fromList([...outPkt, ...exitPkt]),
                  ).encode(),
                );
                client.add(
                  AdbPacket(command: AdbCommand.clse, arg0: remoteId, arg1: localId).encode(),
                );
              } else if (dest == 'localabstract:scrcpy_00001234') {
                client.add(
                  AdbPacket(
                    command: AdbCommand.wrte,
                    arg0: remoteId,
                    arg1: localId,
                    data: Uint8List.fromList([0x00]),
                  ).encode(),
                );
              }
            } else if (pkt.command == AdbCommand.wrte) {
              final localId = pkt.arg0;
              final remoteId = pkt.arg1;
              client.add(
                AdbPacket(command: AdbCommand.okay, arg0: remoteId, arg1: localId).encode(),
              );
              // Parse sync commands inside WRTE payload.
              final data = pkt.data;
              if (data.length >= 8) {
                final tag = ascii.decode(data.sublist(0, 4));
                final len = ByteData.sublistView(data, 4, 8).getUint32(0, Endian.little);
                if (tag == 'SEND') {
                  pushedPath = utf8.decode(data.sublist(8, 8 + len));
                } else if (tag == 'DATA') {
                  pushedFile = Uint8List.fromList(data.sublist(8, 8 + len));
                } else if (tag == 'DONE') {
                  final ok = Uint8List(8)..setRange(0, 4, ascii.encode('OKAY'));
                  client.add(
                    AdbPacket(
                      command: AdbCommand.wrte,
                      arg0: remoteId,
                      arg1: localId,
                      data: ok,
                    ).encode(),
                  );
                } else if (tag == 'STAT') {
                  final stat = Uint8List(16)..setRange(0, 4, ascii.encode('STAT'));
                  final bd = ByteData.sublistView(stat);
                  bd.setUint32(4, 0x81A4, Endian.little);
                  bd.setUint32(8, pushedFile?.length ?? 0, Endian.little);
                  bd.setUint32(12, 1700000000, Endian.little);
                  client.add(
                    AdbPacket(
                      command: AdbCommand.wrte,
                      arg0: remoteId,
                      arg1: localId,
                      data: stat,
                    ).encode(),
                  );
                }
              }
            }
          }
        });
      });

      var awaitedAuth = false;
      final keyPair = AdbKeyPair.generate();
      final conn = await AdbConnection.connect(
        InternetAddress.loopbackIPv4.address,
        port: server.port,
        keyPair: keyPair,
        onAwaitingAuthorization: () => awaitedAuth = true,
      );
      addTearDown(conn.close);

      expect(authCount, 2);
      expect(sawPubKey, isTrue);
      expect(awaitedAuth, isTrue);
      expect(conn.deviceInfo.model, 'Chromecast');
      expect(conn.deviceInfo.supportsShellV2, isTrue);

      final shellRes = await conn.shell('echo hi');
      expect(shellRes.exitCode, 0);
      expect(shellRes.stdout, 'hello tv\n');

      final sync = await conn.openSync();
      final payload = Uint8List.fromList([1, 2, 3, 4, 5]);
      await sync.push('/data/local/tmp/scrcpy-server.jar', payload);
      expect(pushedPath, '/data/local/tmp/scrcpy-server.jar,33188');
      expect(pushedFile, orderedEquals(payload));
      final stat = await sync.stat('/data/local/tmp/scrcpy-server.jar');
      expect(stat.exists, isTrue);
      expect(stat.size, 5);
      await sync.close();

      final raw = await conn.openRaw('localabstract:scrcpy_00001234');
      final reader = AdbStreamReader(raw);
      expect(await reader.readUint8(), 0);
      await reader.dispose();
      await raw.close();
    });
  });
}
