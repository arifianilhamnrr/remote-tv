import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// RSA-2048 key pair compatible with Android `adbd` authentication (`adbkey`).
final class AdbKeyPair {
  AdbKeyPair({
    required this.modulus,
    required this.publicExponent,
    required this.privateExponent,
    required this.p,
    required this.q,
  }) : assert(modulus.bitLength <= 2048, 'ADB requires <= 2048-bit RSA modulus');

  final BigInt modulus;
  final BigInt publicExponent;
  final BigInt privateExponent;
  final BigInt p;
  final BigInt q;

  /// Generates a fresh 2048-bit RSA key pair with exponent 65537.
  factory AdbKeyPair.generate() {
    final secureRandom = FortunaRandom();
    final rng = Random.secure();
    final seed = Uint8List.fromList(List<int>.generate(32, (_) => rng.nextInt(256)));
    secureRandom.seed(KeyParameter(seed));

    final keyGen = RSAKeyGenerator()
      ..init(
        ParametersWithRandom(
          RSAKeyGeneratorParameters(BigInt.from(65537), 2048, 64),
          secureRandom,
        ),
      );
    final pair = keyGen.generateKeyPair();
    final priv = pair.privateKey;
    return AdbKeyPair(
      modulus: priv.modulus!,
      publicExponent: priv.publicExponent!,
      privateExponent: priv.privateExponent!,
      p: priv.p!,
      q: priv.q!,
    );
  }

  /// Restores a key pair from a PKCS#1 `RSA PRIVATE KEY` PEM string.
  factory AdbKeyPair.fromPem(String pem) {
    final lines = pem
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty && !line.startsWith('-----'))
        .join();
    final der = base64Decode(lines);
    final reader = _DerReader(der);
    final seq = reader.readSequence();
    seq.readInteger(); // version = 0
    final n = seq.readInteger();
    final e = seq.readInteger();
    final d = seq.readInteger();
    final p = seq.readInteger();
    final q = seq.readInteger();
    return AdbKeyPair(
      modulus: n,
      publicExponent: e,
      privateExponent: d,
      p: p,
      q: q,
    );
  }

  /// Exports this key pair as a PKCS#1 `RSA PRIVATE KEY` PEM string.
  String toPem() {
    final dp = privateExponent % (p - BigInt.one);
    final dq = privateExponent % (q - BigInt.one);
    final qInv = q.modInverse(p);

    final der = _encodeDerSequence([
      _encodeDerInteger(BigInt.zero),
      _encodeDerInteger(modulus),
      _encodeDerInteger(publicExponent),
      _encodeDerInteger(privateExponent),
      _encodeDerInteger(p),
      _encodeDerInteger(q),
      _encodeDerInteger(dp),
      _encodeDerInteger(dq),
      _encodeDerInteger(qInv),
    ]);
    final b64 = base64Encode(der);
    final buf = StringBuffer('-----BEGIN RSA PRIVATE KEY-----\n');
    for (var i = 0; i < b64.length; i += 64) {
      final end = (i + 64 < b64.length) ? i + 64 : b64.length;
      buf.writeln(b64.substring(i, end));
    }
    buf.write('-----END RSA PRIVATE KEY-----\n');
    return buf.toString();
  }

  /// Signs the 20-byte ADB AUTH token with RSA PKCS#1 v1.5 SHA-1 DigestInfo.
  ///
  /// Note: ADB treats the 20-byte token directly as the SHA-1 digest without
  /// re-hashing it.
  Uint8List signToken(Uint8List token) {
    const digestInfoPrefix = <int>[
      0x30, 0x21, 0x30, 0x09, 0x06, 0x05, 0x2b, 0x0e,
      0x03, 0x02, 0x1a, 0x05, 0x00, 0x04, 0x14,
    ];
    final keyBytes = (modulus.bitLength + 7) ~/ 8;
    final t = Uint8List.fromList([...digestInfoPrefix, ...token]);
    final psLen = keyBytes - t.length - 3;
    if (psLen < 8) {
      throw StateError('RSA modulus too short for ADB signature');
    }

    final em = Uint8List(keyBytes);
    em[0] = 0x00;
    em[1] = 0x01;
    em.fillRange(2, 2 + psLen, 0xFF);
    em[2 + psLen] = 0x00;
    em.setRange(3 + psLen, keyBytes, t);

    final m = _bytesToBigInt(em);
    final s = m.modPow(privateExponent, modulus);
    return _bigIntToFixedBytes(s, keyBytes);
  }

  /// Encodes the public key in Android's `RSAPublicKey` binary struct + base64
  /// suitable for `AUTH(RSAPUBLICKEY)` (NUL-terminated `<b64> <label>\0`).
  Uint8List encodeAndroidPublicKey({String label = 'remote-tv@flutter'}) {
    const numWords = 64; // 2048 / 32
    final mask32 = (BigInt.one << 32) - BigInt.one;
    final r32 = BigInt.one << 32;
    final n0 = modulus & mask32;
    final n0Inv = (r32 - n0.modInverse(r32)) & mask32;
    final rr = (BigInt.one << (2048 * 2)) % modulus;

    // 4 (len) + 4 (n0inv) + 256 (n) + 256 (rr) + 4 (exponent) = 524 bytes.
    final structBytes = Uint8List(524);
    final bd = ByteData.sublistView(structBytes);
    bd.setUint32(0, numWords, Endian.little);
    bd.setUint32(4, n0Inv.toInt(), Endian.little);

    for (var i = 0; i < numWords; i++) {
      final nWord = ((modulus >> (32 * i)) & mask32).toInt();
      final rrWord = ((rr >> (32 * i)) & mask32).toInt();
      bd.setUint32(8 + i * 4, nWord, Endian.little);
      bd.setUint32(8 + numWords * 4 + i * 4, rrWord, Endian.little);
    }
    bd.setUint32(8 + numWords * 8, publicExponent.toInt(), Endian.little);

    final encoded = '${base64Encode(structBytes)} $label\x00';
    return Uint8List.fromList(utf8.encode(encoded));
  }
}

BigInt _bytesToBigInt(Uint8List bytes) {
  var result = BigInt.zero;
  for (final b in bytes) {
    result = (result << 8) | BigInt.from(b);
  }
  return result;
}

Uint8List _bigIntToFixedBytes(BigInt value, int length) {
  final out = Uint8List(length);
  var v = value;
  for (var i = length - 1; i >= 0; i--) {
    out[i] = (v & BigInt.from(0xFF)).toInt();
    v = v >> 8;
  }
  return out;
}

Uint8List _encodeDerInteger(BigInt value) {
  if (value == BigInt.zero) {
    return Uint8List.fromList([0x02, 0x01, 0x00]);
  }
  final hex = value.toRadixString(16);
  final paddedHex = hex.length.isOdd ? '0$hex' : hex;
  final bytes = <int>[];
  for (var i = 0; i < paddedHex.length; i += 2) {
    bytes.add(int.parse(paddedHex.substring(i, i + 2), radix: 16));
  }
  if ((bytes.first & 0x80) != 0) {
    bytes.insert(0, 0x00);
  }
  return Uint8List.fromList([0x02, ..._encodeDerLength(bytes.length), ...bytes]);
}

Uint8List _encodeDerSequence(List<Uint8List> items) {
  final body = BytesBuilder();
  for (final item in items) {
    body.add(item);
  }
  final bytes = body.toBytes();
  return Uint8List.fromList([0x30, ..._encodeDerLength(bytes.length), ...bytes]);
}

List<int> _encodeDerLength(int len) {
  if (len < 0x80) return [len];
  final out = <int>[];
  var v = len;
  while (v > 0) {
    out.insert(0, v & 0xFF);
    v >>= 8;
  }
  return [0x80 | out.length, ...out];
}

final class _DerReader {
  _DerReader(this._bytes, [this._offset = 0, int? end])
      : _end = end ?? _bytes.length;

  final Uint8List _bytes;
  int _offset;
  final int _end;

  _DerReader readSequence() {
    final tag = _bytes[_offset++];
    if (tag != 0x30) {
      throw FormatException('Expected DER SEQUENCE (0x30), got 0x${tag.toRadixString(16)}');
    }
    final len = _readLength();
    final sub = _DerReader(_bytes, _offset, _offset + len);
    _offset += len;
    return sub;
  }

  BigInt readInteger() {
    final tag = _bytes[_offset++];
    if (tag != 0x02) {
      throw FormatException('Expected DER INTEGER (0x02), got 0x${tag.toRadixString(16)}');
    }
    final len = _readLength();
    final slice = Uint8List.sublistView(_bytes, _offset, _offset + len);
    _offset += len;
    return _bytesToBigInt(slice);
  }

  int _readLength() {
    if (_offset >= _end) throw const FormatException('Unexpected EOF in DER length');
    final first = _bytes[_offset++];
    if ((first & 0x80) == 0) return first;
    final count = first & 0x7F;
    var len = 0;
    for (var i = 0; i < count; i++) {
      len = (len << 8) | _bytes[_offset++];
    }
    return len;
  }
}
