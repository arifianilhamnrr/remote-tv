import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

/// Thrown when the entered 6-character hex pairing PIN fails local checksum
/// verification against client + server certificates.
final class AtvPairingPinMismatchException implements Exception {
  const AtvPairingPinMismatchException(this.message);
  final String message;

  @override
  String toString() => 'AtvPairingPinMismatchException: $message';
}

/// Client RSA-2048 identity + self-signed X.509 v3 certificate for Android TV
/// Remote Protocol v2 mutual TLS authentication.
final class AtvIdentity {
  AtvIdentity({
    required this.certPem,
    required this.keyPem,
    required this.modulus,
    required this.publicExponent,
  });

  final String certPem;
  final String keyPem;
  final BigInt modulus;
  final BigInt publicExponent;

  /// Generates a fresh 2048-bit RSA keypair and self-signed X.509 v3 cert.
  factory AtvIdentity.generate({String commonName = 'remote-tv'}) {
    final secureRandom = FortunaRandom();
    final rng = Random.secure();
    secureRandom.seed(
      KeyParameter(
        Uint8List.fromList(List<int>.generate(32, (_) => rng.nextInt(256))),
      ),
    );

    final keyGen = RSAKeyGenerator()
      ..init(
        ParametersWithRandom(
          RSAKeyGeneratorParameters(BigInt.from(65537), 2048, 64),
          secureRandom,
        ),
      );
    final pair = keyGen.generateKeyPair();
    final pub = pair.publicKey;
    final priv = pair.privateKey;

    final keyPem = _encodePkcs1PrivateKeyPem(priv);
    final certDer = _buildSelfSignedX509Der(
      commonName: commonName,
      pub: pub,
      priv: priv,
    );
    final certPem = _wrapPem('CERTIFICATE', certDer);

    return AtvIdentity(
      certPem: certPem,
      keyPem: keyPem,
      modulus: pub.modulus!,
      publicExponent: pub.exponent!,
    );
  }

  /// Restores an [AtvIdentity] from stored PEM strings.
  factory AtvIdentity.fromPem({
    required String certPem,
    required String keyPem,
  }) {
    final certDer = _unwrapPem(certPem);
    final (mod, exp) = extractRsaModulusAndExponentFromDer(certDer);
    return AtvIdentity(
      certPem: certPem,
      keyPem: keyPem,
      modulus: mod,
      publicExponent: exp,
    );
  }

  /// Extracts `(modulus, publicExponent)` from an X.509 DER certificate.
  static (BigInt modulus, BigInt exponent) extractRsaModulusAndExponentFromDer(
    Uint8List certDer,
  ) {
    final root = _Asn1Cursor(certDer).readTlv(0x30); // Certificate
    final tbs = root.readTlv(0x30); // TBSCertificate
    if (tbs.peekTag() == 0xA0) {
      tbs.skipNext(); // [0] version
    }
    tbs.skipNext(); // serialNumber
    tbs.skipNext(); // signature
    tbs.skipNext(); // issuer
    tbs.skipNext(); // validity
    tbs.skipNext(); // subject
    final spki = tbs.readTlv(0x30); // SubjectPublicKeyInfo
    spki.skipNext(); // AlgorithmIdentifier
    final bitString = spki.readRawBytes(0x03); // BIT STRING
    // First byte of BIT STRING is unused bits count (0x00).
    final rsaPubBytes = Uint8List.sublistView(bitString, 1);
    final rsaSeq = _Asn1Cursor(rsaPubBytes).readTlv(0x30);
    final modulus = rsaSeq.readPositiveInteger();
    final exponent = rsaSeq.readPositiveInteger();
    return (modulus, exponent);
  }

  /// Converts a positive integer to big-endian unsigned bytes (no sign byte).
  static Uint8List bigIntToUnsignedBytes(BigInt value) {
    if (value == BigInt.zero) return Uint8List.fromList([0]);
    var hex = value.toRadixString(16);
    if (hex.length.isOdd) hex = '0$hex';
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  /// Computes and validates the Polo pairing secret for a 6-char hex [pinHex].
  static Uint8List computePairingSecret({
    required AtvIdentity clientIdentity,
    required Uint8List serverCertDer,
    required String pinHex,
  }) {
    final normalized = pinHex.trim().toUpperCase();
    if (normalized.length != 6 || !RegExp(r'^[0-9A-F]{6}$').hasMatch(normalized)) {
      throw const AtvPairingPinMismatchException(
        'Pairing PIN must be exactly 6 hexadecimal characters.',
      );
    }

    final (serverMod, serverExp) = extractRsaModulusAndExponentFromDer(
      serverCertDer,
    );
    final pinSuffix = _hexToBytes(normalized.substring(2));
    final expectedFirstByte = int.parse(normalized.substring(0, 2), radix: 16);

    final builder = BytesBuilder(copy: false)
      ..add(bigIntToUnsignedBytes(clientIdentity.modulus))
      ..add(bigIntToUnsignedBytes(clientIdentity.publicExponent))
      ..add(bigIntToUnsignedBytes(serverMod))
      ..add(bigIntToUnsignedBytes(serverExp))
      ..add(pinSuffix);

    final digest = Uint8List.fromList(sha256.convert(builder.toBytes()).bytes);
    if (digest[0] != expectedFirstByte) {
      throw const AtvPairingPinMismatchException(
        'Pairing PIN does not match device challenge checksum.',
      );
    }
    return digest;
  }
}

Uint8List _hexToBytes(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _wrapPem(String label, Uint8List der) {
  final b64 = base64Encode(der);
  final buf = StringBuffer('-----BEGIN $label-----\n');
  for (var i = 0; i < b64.length; i += 64) {
    final end = (i + 64 < b64.length) ? i + 64 : b64.length;
    buf.writeln(b64.substring(i, end));
  }
  buf.write('-----END $label-----\n');
  return buf.toString();
}

Uint8List _unwrapPem(String pem) {
  final body = pem
      .split('\n')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty && !e.startsWith('-----'))
      .join();
  return base64Decode(body);
}

String _encodePkcs1PrivateKeyPem(RSAPrivateKey priv) {
  final p = priv.p!;
  final q = priv.q!;
  final d = priv.privateExponent!;
  final dp = d % (p - BigInt.one);
  final dq = d % (q - BigInt.one);
  final qInv = q.modInverse(p);

  final der = _derSequence([
    _derInteger(BigInt.zero),
    _derInteger(priv.modulus!),
    _derInteger(priv.publicExponent!),
    _derInteger(d),
    _derInteger(p),
    _derInteger(q),
    _derInteger(dp),
    _derInteger(dq),
    _derInteger(qInv),
  ]);
  return _wrapPem('RSA PRIVATE KEY', der);
}

Uint8List _buildSelfSignedX509Der({
  required String commonName,
  required RSAPublicKey pub,
  required RSAPrivateKey priv,
}) {
  // OIDs:
  // sha256WithRSAEncryption: 1.2.840.113549.1.1.11
  final sigAlgOid = _derOid([1, 2, 840, 113549, 1, 1, 11]);
  final sigAlgSeq = _derSequence([sigAlgOid, _derNull()]);
  // rsaEncryption: 1.2.840.113549.1.1.1
  final rsaOid = _derOid([1, 2, 840, 113549, 1, 1, 1]);
  final rsaAlgSeq = _derSequence([rsaOid, _derNull()]);

  final cnOid = _derOid([2, 5, 4, 3]); // commonName
  final nameAttr = _derSequence([cnOid, _derUtf8String(commonName)]);
  final nameRdn = _derSet([nameAttr]);
  final name = _derSequence([nameRdn]);

  final now = DateTime.now().toUtc().subtract(const Duration(days: 1));
  final expiry = now.add(const Duration(days: 3650));
  final validity = _derSequence([_derUtcTime(now), _derUtcTime(expiry)]);

  final rsaPubKey = _derSequence([
    _derInteger(pub.modulus!),
    _derInteger(pub.exponent!),
  ]);
  final spki = _derSequence([rsaAlgSeq, _derBitString(rsaPubKey)]);

  // Extensions: BasicConstraints (2.5.29.19) + SubjectAltName (2.5.29.17)
  final basicConstraintsVal = _derSequence([
    _derBoolean(true),
    _derInteger(BigInt.zero),
  ]);
  final basicConstraintsExt = _derSequence([
    _derOid([2, 5, 29, 19]),
    _derOctetString(basicConstraintsVal),
  ]);
  final sanDns = _derTag(0x82, Uint8List.fromList(utf8.encode(commonName)));
  final sanExt = _derSequence([
    _derOid([2, 5, 29, 17]),
    _derOctetString(_derSequence([sanDns])),
  ]);
  final extensions = _derTag(0xA3, _derSequence([basicConstraintsExt, sanExt]));

  final serial = BigInt.from(1000 + Random.secure().nextInt(1 << 30));
  final tbs = _derSequence([
    _derTag(0xA0, _derInteger(BigInt.from(2))), // v3
    _derInteger(serial),
    sigAlgSeq,
    name,
    validity,
    name,
    spki,
    extensions,
  ]);

  final signer = RSASigner(SHA256Digest(), '0609608648016503040201');
  signer.init(true, PrivateKeyParameter<RSAPrivateKey>(priv));
  final signature = signer.generateSignature(tbs).bytes;

  return _derSequence([tbs, sigAlgSeq, _derBitString(signature)]);
}

Uint8List _derTag(int tag, Uint8List content) {
  final len = _derLength(content.length);
  final out = Uint8List(1 + len.length + content.length);
  out[0] = tag;
  out.setRange(1, 1 + len.length, len);
  out.setRange(1 + len.length, out.length, content);
  return out;
}

Uint8List _derSequence(List<Uint8List> items) {
  final b = BytesBuilder(copy: false);
  for (final item in items) {
    b.add(item);
  }
  return _derTag(0x30, b.toBytes());
}

Uint8List _derSet(List<Uint8List> items) {
  final b = BytesBuilder(copy: false);
  for (final item in items) {
    b.add(item);
  }
  return _derTag(0x31, b.toBytes());
}

Uint8List _derNull() => Uint8List.fromList([0x05, 0x00]);

Uint8List _derBoolean(bool val) =>
    Uint8List.fromList([0x01, 0x01, val ? 0xFF : 0x00]);

Uint8List _derOctetString(Uint8List bytes) => _derTag(0x04, bytes);

Uint8List _derBitString(Uint8List bytes) {
  final out = Uint8List(1 + bytes.length);
  out[0] = 0x00;
  out.setRange(1, out.length, bytes);
  return _derTag(0x03, out);
}

Uint8List _derUtf8String(String s) =>
    _derTag(0x0C, Uint8List.fromList(utf8.encode(s)));

Uint8List _derUtcTime(DateTime dt) {
  String two(int v) => v.toString().padLeft(2, '0');
  final yy = two(dt.year % 100);
  final s =
      '$yy${two(dt.month)}${two(dt.day)}${two(dt.hour)}${two(dt.minute)}${two(dt.second)}Z';
  return _derTag(0x17, Uint8List.fromList(ascii.encode(s)));
}

Uint8List _derInteger(BigInt value) {
  if (value == BigInt.zero) {
    return Uint8List.fromList([0x02, 0x01, 0x00]);
  }
  final unsigned = AtvIdentity.bigIntToUnsignedBytes(value);
  final needsZero = (unsigned[0] & 0x80) != 0;
  final body = needsZero ? Uint8List.fromList([0x00, ...unsigned]) : unsigned;
  return _derTag(0x02, body);
}

Uint8List _derOid(List<int> arcs) {
  final bytes = BytesBuilder();
  bytes.addByte(arcs[0] * 40 + arcs[1]);
  for (var i = 2; i < arcs.length; i++) {
    var v = arcs[i];
    final parts = <int>[v & 0x7F];
    v >>= 7;
    while (v > 0) {
      parts.insert(0, (v & 0x7F) | 0x80);
      v >>= 7;
    }
    bytes.add(parts);
  }
  return _derTag(0x06, bytes.toBytes());
}

List<int> _derLength(int len) {
  if (len < 0x80) return [len];
  final out = <int>[];
  var v = len;
  while (v > 0) {
    out.insert(0, v & 0xFF);
    v >>= 8;
  }
  return [0x80 | out.length, ...out];
}

final class _Asn1Cursor {
  _Asn1Cursor(this._bytes, [this._offset = 0, int? end])
      : _end = end ?? _bytes.length;

  final Uint8List _bytes;
  int _offset;
  final int _end;

  int peekTag() => _bytes[_offset];

  _Asn1Cursor readTlv(int expectedTag) {
    final tag = _bytes[_offset++];
    if (tag != expectedTag) {
      throw FormatException(
        'ASN.1 expected tag 0x${expectedTag.toRadixString(16)}, '
        'got 0x${tag.toRadixString(16)}',
      );
    }
    final len = _readLength();
    final sub = _Asn1Cursor(_bytes, _offset, _offset + len);
    _offset += len;
    return sub;
  }

  Uint8List readRawBytes(int expectedTag) {
    final tag = _bytes[_offset++];
    if (tag != expectedTag) {
      throw FormatException(
        'ASN.1 expected tag 0x${expectedTag.toRadixString(16)}, '
        'got 0x${tag.toRadixString(16)}',
      );
    }
    final len = _readLength();
    final slice = Uint8List.sublistView(_bytes, _offset, _offset + len);
    _offset += len;
    return slice;
  }

  BigInt readPositiveInteger() {
    final raw = readRawBytes(0x02);
    var value = BigInt.zero;
    for (final b in raw) {
      value = (value << 8) | BigInt.from(b);
    }
    return value;
  }

  void skipNext() {
    _offset++;
    final len = _readLength();
    _offset += len;
  }

  int _readLength() {
    if (_offset >= _end) throw const FormatException('ASN.1 unexpected EOF');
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
