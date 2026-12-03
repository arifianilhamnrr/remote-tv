import 'dart:convert';
import 'dart:typed_data';

/// Protobuf wire types.
abstract final class _WireType {
  static const int varint = 0;
  static const int fixed64 = 1;
  static const int lengthDelimited = 2;
  static const int fixed32 = 5;
}

/// Low-level Protobuf varint + wire encoder.
final class ProtoWriter {
  final BytesBuilder _buf = BytesBuilder(copy: false);

  void writeVarint(int value) {
    var v = value;
    while ((v & ~0x7F) != 0) {
      _buf.addByte((v & 0x7F) | 0x80);
      v = v >>> 7;
    }
    _buf.addByte(v & 0x7F);
  }

  void writeTag(int fieldNumber, int wireType) {
    writeVarint((fieldNumber << 3) | wireType);
  }

  void writeUint32Field(int fieldNumber, int value, {bool writeZero = false}) {
    if (value == 0 && !writeZero) return;
    writeTag(fieldNumber, _WireType.varint);
    writeVarint(value);
  }

  void writeBoolField(int fieldNumber, bool value, {bool writeFalse = false}) {
    if (!value && !writeFalse) return;
    writeTag(fieldNumber, _WireType.varint);
    writeVarint(value ? 1 : 0);
  }

  void writeStringField(int fieldNumber, String value, {bool writeEmpty = false}) {
    if (value.isEmpty && !writeEmpty) return;
    writeBytesField(fieldNumber, utf8.encode(value), writeEmpty: true);
  }

  void writeBytesField(
    int fieldNumber,
    List<int> value, {
    bool writeEmpty = false,
  }) {
    if (value.isEmpty && !writeEmpty) return;
    writeTag(fieldNumber, _WireType.lengthDelimited);
    writeVarint(value.length);
    if (value.isNotEmpty) {
      _buf.add(value);
    }
  }

  void writeMessageField(int fieldNumber, Uint8List encoded) {
    writeTag(fieldNumber, _WireType.lengthDelimited);
    writeVarint(encoded.length);
    if (encoded.isNotEmpty) {
      _buf.add(encoded);
    }
  }

  Uint8List toBytes() => _buf.toBytes();
}

/// Low-level Protobuf wire decoder.
final class ProtoReader {
  ProtoReader(this._bytes);

  final Uint8List _bytes;
  int _offset = 0;

  bool get isAtEnd => _offset >= _bytes.length;

  int readVarint() {
    var result = 0;
    var shift = 0;
    while (_offset < _bytes.length) {
      final b = _bytes[_offset++];
      result |= (b & 0x7F) << shift;
      if ((b & 0x80) == 0) return result;
      shift += 7;
      if (shift > 63) {
        throw const FormatException('Protobuf varint overflow');
      }
    }
    throw const FormatException('Truncated protobuf varint');
  }

  (int fieldNumber, int wireType) readTag() {
    final key = readVarint();
    return (key >>> 3, key & 0x07);
  }

  Uint8List readBytes() {
    final len = readVarint();
    if (_offset + len > _bytes.length) {
      throw const FormatException('Truncated protobuf length-delimited field');
    }
    final out = Uint8List.sublistView(_bytes, _offset, _offset + len);
    _offset += len;
    return out;
  }

  String readString() => utf8.decode(readBytes(), allowMalformed: true);

  void skipField(int wireType) {
    switch (wireType) {
      case _WireType.varint:
        readVarint();
      case _WireType.fixed64:
        _offset += 8;
      case _WireType.lengthDelimited:
        readBytes();
      case _WireType.fixed32:
        _offset += 4;
      default:
        throw FormatException('Unsupported protobuf wire type: $wireType');
    }
  }
}

/// Length-prefixed Protobuf stream framer (varint length + payload).
final class VarintFrameDecoder {
  final BytesBuilder _buffer = BytesBuilder(copy: false);

  static Uint8List frame(Uint8List payload) {
    final writer = ProtoWriter();
    writer.writeVarint(payload.length);
    final header = writer.toBytes();
    final out = Uint8List(header.length + payload.length);
    out.setRange(0, header.length, header);
    out.setRange(header.length, out.length, payload);
    return out;
  }

  List<Uint8List> add(Uint8List chunk) {
    if (chunk.isEmpty) return const [];
    _buffer.add(chunk);
    final bytes = _buffer.toBytes();
    final messages = <Uint8List>[];
    var offset = 0;

    while (offset < bytes.length) {
      var len = 0;
      var shift = 0;
      var cursor = offset;
      var complete = false;
      while (cursor < bytes.length) {
        final b = bytes[cursor++];
        len |= (b & 0x7F) << shift;
        if ((b & 0x80) == 0) {
          complete = true;
          break;
        }
        shift += 7;
        if (shift > 35) throw const FormatException('Frame length varint overflow');
      }
      if (!complete || bytes.length - cursor < len) {
        break;
      }
      messages.add(Uint8List.fromList(bytes.sublist(cursor, cursor + len)));
      offset = cursor + len;
    }

    if (offset > 0) {
      _buffer.clear();
      if (offset < bytes.length) {
        _buffer.add(Uint8List.sublistView(bytes, offset));
      }
    }
    return messages;
  }
}

// =============================================================================
// Polo pairing messages (`polo.proto`)
// =============================================================================

abstract final class PoloStatus {
  static const int ok = 200;
  static const int error = 400;
  static const int badConfiguration = 401;
  static const int badSecret = 402;
}

abstract final class PoloEncodingType {
  static const int unknown = 0;
  static const int alphanumeric = 1;
  static const int numeric = 2;
  static const int hexadecimal = 3;
  static const int qrcode = 4;
}

abstract final class PoloRoleType {
  static const int unknown = 0;
  static const int input = 1;
  static const int output = 2;
}

final class PoloOuterMessage {
  PoloOuterMessage({
    this.protocolVersion = 2,
    this.status = PoloStatus.ok,
    this.pairingRequest,
    this.pairingRequestAck,
    this.options,
    this.configuration,
    this.hasConfigurationAck = false,
    this.secret,
    this.secretAck,
  });

  final int protocolVersion;
  final int status;
  final PoloPairingRequest? pairingRequest;
  final PoloPairingRequestAck? pairingRequestAck;
  final PoloOptions? options;
  final PoloConfiguration? configuration;
  final bool hasConfigurationAck;
  final Uint8List? secret;
  final Uint8List? secretAck;

  Uint8List encode() {
    final w = ProtoWriter();
    w.writeUint32Field(1, protocolVersion, writeZero: true);
    w.writeUint32Field(2, status, writeZero: true);
    if (pairingRequest != null) {
      w.writeMessageField(10, pairingRequest!.encode());
    }
    if (pairingRequestAck != null) {
      w.writeMessageField(11, pairingRequestAck!.encode());
    }
    if (options != null) {
      w.writeMessageField(20, options!.encode());
    }
    if (configuration != null) {
      w.writeMessageField(30, configuration!.encode());
    }
    if (hasConfigurationAck) {
      w.writeMessageField(31, Uint8List(0));
    }
    if (secret != null) {
      final sw = ProtoWriter()..writeBytesField(1, secret!, writeEmpty: true);
      w.writeMessageField(40, sw.toBytes());
    }
    if (secretAck != null) {
      final sw = ProtoWriter()..writeBytesField(1, secretAck!, writeEmpty: true);
      w.writeMessageField(41, sw.toBytes());
    }
    return w.toBytes();
  }

  static PoloOuterMessage decode(Uint8List bytes) {
    final r = ProtoReader(bytes);
    var version = 1;
    var status = PoloStatus.ok;
    PoloPairingRequest? req;
    PoloPairingRequestAck? reqAck;
    PoloOptions? opts;
    PoloConfiguration? cfg;
    var cfgAck = false;
    Uint8List? secret;
    Uint8List? secretAck;

    while (!r.isAtEnd) {
      final (field, wire) = r.readTag();
      switch (field) {
        case 1:
          version = r.readVarint();
        case 2:
          status = r.readVarint();
        case 10:
          req = PoloPairingRequest.decode(r.readBytes());
        case 11:
          reqAck = PoloPairingRequestAck.decode(r.readBytes());
        case 20:
          opts = PoloOptions.decode(r.readBytes());
        case 30:
          cfg = PoloConfiguration.decode(r.readBytes());
        case 31:
          r.readBytes();
          cfgAck = true;
        case 40:
          secret = _decodeSingleBytesField(r.readBytes(), 1);
        case 41:
          secretAck = _decodeSingleBytesField(r.readBytes(), 1);
        default:
          r.skipField(wire);
      }
    }

    return PoloOuterMessage(
      protocolVersion: version,
      status: status,
      pairingRequest: req,
      pairingRequestAck: reqAck,
      options: opts,
      configuration: cfg,
      hasConfigurationAck: cfgAck,
      secret: secret,
      secretAck: secretAck,
    );
  }
}

final class PoloPairingRequest {
  const PoloPairingRequest({required this.serviceName, this.clientName});
  final String serviceName;
  final String? clientName;

  Uint8List encode() {
    final w = ProtoWriter()..writeStringField(1, serviceName, writeEmpty: true);
    if (clientName != null) w.writeStringField(2, clientName!);
    return w.toBytes();
  }

  static PoloPairingRequest decode(Uint8List bytes) {
    final r = ProtoReader(bytes);
    var service = '';
    String? client;
    while (!r.isAtEnd) {
      final (f, wt) = r.readTag();
      switch (f) {
        case 1:
          service = r.readString();
        case 2:
          client = r.readString();
        default:
          r.skipField(wt);
      }
    }
    return PoloPairingRequest(serviceName: service, clientName: client);
  }
}

final class PoloPairingRequestAck {
  const PoloPairingRequestAck({this.serverName});
  final String? serverName;

  Uint8List encode() {
    final w = ProtoWriter();
    if (serverName != null) w.writeStringField(1, serverName!);
    return w.toBytes();
  }

  static PoloPairingRequestAck decode(Uint8List bytes) {
    final r = ProtoReader(bytes);
    String? server;
    while (!r.isAtEnd) {
      final (f, wt) = r.readTag();
      if (f == 1) {
        server = r.readString();
      } else {
        r.skipField(wt);
      }
    }
    return PoloPairingRequestAck(serverName: server);
  }
}

final class PoloEncoding {
  const PoloEncoding({required this.type, required this.symbolLength});
  final int type;
  final int symbolLength;

  Uint8List encode() {
    final w = ProtoWriter()
      ..writeUint32Field(1, type, writeZero: true)
      ..writeUint32Field(2, symbolLength, writeZero: true);
    return w.toBytes();
  }

  static PoloEncoding decode(Uint8List bytes) {
    final r = ProtoReader(bytes);
    var type = 0;
    var symLen = 0;
    while (!r.isAtEnd) {
      final (f, wt) = r.readTag();
      switch (f) {
        case 1:
          type = r.readVarint();
        case 2:
          symLen = r.readVarint();
        default:
          r.skipField(wt);
      }
    }
    return PoloEncoding(type: type, symbolLength: symLen);
  }
}

final class PoloOptions {
  const PoloOptions({
    this.inputEncodings = const [],
    this.outputEncodings = const [],
    this.preferredRole,
  });

  final List<PoloEncoding> inputEncodings;
  final List<PoloEncoding> outputEncodings;
  final int? preferredRole;

  Uint8List encode() {
    final w = ProtoWriter();
    for (final enc in inputEncodings) {
      w.writeMessageField(1, enc.encode());
    }
    for (final enc in outputEncodings) {
      w.writeMessageField(2, enc.encode());
    }
    if (preferredRole != null) {
      w.writeUint32Field(3, preferredRole!, writeZero: true);
    }
    return w.toBytes();
  }

  static PoloOptions decode(Uint8List bytes) {
    final r = ProtoReader(bytes);
    final inputs = <PoloEncoding>[];
    final outputs = <PoloEncoding>[];
    int? role;
    while (!r.isAtEnd) {
      final (f, wt) = r.readTag();
      switch (f) {
        case 1:
          inputs.add(PoloEncoding.decode(r.readBytes()));
        case 2:
          outputs.add(PoloEncoding.decode(r.readBytes()));
        case 3:
          role = r.readVarint();
        default:
          r.skipField(wt);
      }
    }
    return PoloOptions(
      inputEncodings: inputs,
      outputEncodings: outputs,
      preferredRole: role,
    );
  }
}

final class PoloConfiguration {
  const PoloConfiguration({required this.encoding, required this.clientRole});
  final PoloEncoding encoding;
  final int clientRole;

  Uint8List encode() {
    final w = ProtoWriter()
      ..writeMessageField(1, encoding.encode())
      ..writeUint32Field(2, clientRole, writeZero: true);
    return w.toBytes();
  }

  static PoloConfiguration decode(Uint8List bytes) {
    final r = ProtoReader(bytes);
    var enc = const PoloEncoding(type: 0, symbolLength: 0);
    var role = 0;
    while (!r.isAtEnd) {
      final (f, wt) = r.readTag();
      switch (f) {
        case 1:
          enc = PoloEncoding.decode(r.readBytes());
        case 2:
          role = r.readVarint();
        default:
          r.skipField(wt);
      }
    }
    return PoloConfiguration(encoding: enc, clientRole: role);
  }
}

// =============================================================================
// Remote session messages (`remotemessage.proto`)
// =============================================================================

abstract final class AtvFeature {
  static const int ping = 1 << 0;
  static const int key = 1 << 1;
  static const int ime = 1 << 2;
  static const int voice = 1 << 3;
  static const int power = 1 << 5;
  static const int volume = 1 << 6;
  static const int appLink = 1 << 9;
}

abstract final class AtvKeyDirection {
  static const int unknown = 0;
  static const int startLong = 1;
  static const int endLong = 2;
  static const int short = 3;
}

final class AtvDeviceInfo {
  const AtvDeviceInfo({
    this.model = '',
    this.vendor = '',
    this.unknown1 = 1,
    this.unknown2 = '1',
    this.packageName = 'atvremote',
    this.appVersion = '1.0.0',
  });

  final String model;
  final String vendor;
  final int unknown1;
  final String unknown2;
  final String packageName;
  final String appVersion;

  Uint8List encode() {
    final w = ProtoWriter()
      ..writeStringField(1, model)
      ..writeStringField(2, vendor)
      ..writeUint32Field(3, unknown1)
      ..writeStringField(4, unknown2)
      ..writeStringField(5, packageName)
      ..writeStringField(6, appVersion);
    return w.toBytes();
  }

  static AtvDeviceInfo decode(Uint8List bytes) {
    final r = ProtoReader(bytes);
    var model = '';
    var vendor = '';
    var u1 = 0;
    var u2 = '';
    var pkg = '';
    var ver = '';
    while (!r.isAtEnd) {
      final (f, wt) = r.readTag();
      switch (f) {
        case 1:
          model = r.readString();
        case 2:
          vendor = r.readString();
        case 3:
          u1 = r.readVarint();
        case 4:
          u2 = r.readString();
        case 5:
          pkg = r.readString();
        case 6:
          ver = r.readString();
        default:
          r.skipField(wt);
      }
    }
    return AtvDeviceInfo(
      model: model,
      vendor: vendor,
      unknown1: u1,
      unknown2: u2,
      packageName: pkg,
      appVersion: ver,
    );
  }
}

final class AtvVolumeInfo {
  const AtvVolumeInfo({
    required this.level,
    required this.max,
    required this.muted,
    this.playerModel = '',
  });

  final int level;
  final int max;
  final bool muted;
  final String playerModel;

  static AtvVolumeInfo decode(Uint8List bytes) {
    final r = ProtoReader(bytes);
    var level = 0;
    var max = 0;
    var muted = false;
    var playerModel = '';
    while (!r.isAtEnd) {
      final (f, wt) = r.readTag();
      switch (f) {
        case 3:
          playerModel = r.readString();
        case 6:
          max = r.readVarint();
        case 7:
          level = r.readVarint();
        case 8:
          muted = r.readVarint() != 0;
        default:
          r.skipField(wt);
      }
    }
    return AtvVolumeInfo(
      level: level,
      max: max,
      muted: muted,
      playerModel: playerModel,
    );
  }
}

final class AtvConfigure {
  const AtvConfigure({required this.featuresMask, required this.deviceInfo});
  final int featuresMask;
  final AtvDeviceInfo deviceInfo;

  Uint8List encode() {
    final w = ProtoWriter()
      ..writeUint32Field(1, featuresMask)
      ..writeMessageField(2, deviceInfo.encode());
    return w.toBytes();
  }

  static AtvConfigure decode(Uint8List bytes) {
    final r = ProtoReader(bytes);
    var mask = 0;
    var info = const AtvDeviceInfo();
    while (!r.isAtEnd) {
      final (f, wt) = r.readTag();
      switch (f) {
        case 1:
          mask = r.readVarint();
        case 2:
          info = AtvDeviceInfo.decode(r.readBytes());
        default:
          r.skipField(wt);
      }
    }
    return AtvConfigure(featuresMask: mask, deviceInfo: info);
  }
}

final class AtvImeState {
  const AtvImeState({
    this.imeCounter = 0,
    this.fieldCounter = 0,
    this.appPackage = '',
    this.appLabel = '',
    this.fieldLabel = '',
    this.fieldValue = '',
    this.showKeyboard = false,
  });

  final int imeCounter;
  final int fieldCounter;
  final String appPackage;
  final String appLabel;
  final String fieldLabel;
  final String fieldValue;
  final bool showKeyboard;
}

final class RemoteMessageCodec {
  static Uint8List encodeConfigure(AtvConfigure cfg) {
    final w = ProtoWriter()..writeMessageField(1, cfg.encode());
    return w.toBytes();
  }

  static Uint8List encodeSetActive(int activeFeatures) {
    final inner = ProtoWriter()..writeUint32Field(1, activeFeatures);
    final w = ProtoWriter()..writeMessageField(2, inner.toBytes());
    return w.toBytes();
  }

  static Uint8List encodePingResponse(int val1) {
    final inner = ProtoWriter()..writeUint32Field(1, val1);
    final w = ProtoWriter()..writeMessageField(9, inner.toBytes());
    return w.toBytes();
  }

  static Uint8List encodeKeyInject(
    int keyCode, {
    int direction = AtvKeyDirection.short,
  }) {
    final inner = ProtoWriter()
      ..writeUint32Field(1, keyCode)
      ..writeUint32Field(2, direction);
    final w = ProtoWriter()..writeMessageField(10, inner.toBytes());
    return w.toBytes();
  }

  static Uint8List encodeImeBatchEdit({
    required int imeCounter,
    required int fieldCounter,
    required String text,
  }) {
    final imeObj = ProtoWriter()
      ..writeUint32Field(1, text.length)
      ..writeUint32Field(2, text.length)
      ..writeStringField(3, text);
    final editInfo = ProtoWriter()
      ..writeUint32Field(1, 1)
      ..writeMessageField(2, imeObj.toBytes());
    final batch = ProtoWriter()
      ..writeUint32Field(1, imeCounter)
      ..writeUint32Field(2, fieldCounter)
      ..writeMessageField(3, editInfo.toBytes());
    final w = ProtoWriter()..writeMessageField(21, batch.toBytes());
    return w.toBytes();
  }

  static Uint8List encodeAppLinkLaunch(String appLink) {
    final inner = ProtoWriter()..writeStringField(1, appLink);
    final w = ProtoWriter()..writeMessageField(90, inner.toBytes());
    return w.toBytes();
  }

  static DecodedRemoteMessage decode(Uint8List bytes) {
    final r = ProtoReader(bytes);
    AtvConfigure? configure;
    int? setActive;
    int? pingVal1;
    bool? started;
    AtvVolumeInfo? volume;
    AtvImeState? ime;
    String? errorText;

    while (!r.isAtEnd) {
      final (f, wt) = r.readTag();
      switch (f) {
        case 1:
          configure = AtvConfigure.decode(r.readBytes());
        case 2:
          setActive = _decodeSingleIntField(r.readBytes(), 1);
        case 3:
          r.readBytes();
          errorText = 'Remote error received from Android TV';
        case 8:
          pingVal1 = _decodeSingleIntField(r.readBytes(), 1);
        case 20:
          ime = _decodeImeKeyInject(r.readBytes());
        case 21:
          ime = _decodeImeBatchEdit(r.readBytes());
        case 22:
          ime = _decodeImeShowRequest(r.readBytes());
        case 40:
          started = _decodeSingleIntField(r.readBytes(), 1) != 0;
        case 50:
          volume = AtvVolumeInfo.decode(r.readBytes());
        default:
          r.skipField(wt);
      }
    }

    return DecodedRemoteMessage(
      configure: configure,
      setActive: setActive,
      pingVal1: pingVal1,
      started: started,
      volume: volume,
      ime: ime,
      errorText: errorText,
    );
  }

  static AtvImeState _decodeImeKeyInject(Uint8List bytes) {
    final r = ProtoReader(bytes);
    var imeCounter = 0;
    var fieldCounter = 0;
    var pkg = '';
    var appLabel = '';
    var fieldLabel = '';
    var fieldValue = '';
    while (!r.isAtEnd) {
      final (f, wt) = r.readTag();
      if (f == 1) {
        final ar = ProtoReader(r.readBytes());
        while (!ar.isAtEnd) {
          final (af, awt) = ar.readTag();
          switch (af) {
            case 1:
              imeCounter = ar.readVarint();
            case 10:
              appLabel = ar.readString();
            case 12:
              pkg = ar.readString();
            default:
              ar.skipField(awt);
          }
        }
      } else if (f == 2) {
        final (fc, val, lbl) = _decodeTextFieldStatus(r.readBytes());
        fieldCounter = fc;
        fieldValue = val;
        fieldLabel = lbl;
      } else {
        r.skipField(wt);
      }
    }
    return AtvImeState(
      imeCounter: imeCounter,
      fieldCounter: fieldCounter,
      appPackage: pkg,
      appLabel: appLabel,
      fieldLabel: fieldLabel,
      fieldValue: fieldValue,
    );
  }

  static AtvImeState _decodeImeShowRequest(Uint8List bytes) {
    final r = ProtoReader(bytes);
    var fc = 0;
    var val = '';
    var lbl = '';
    while (!r.isAtEnd) {
      final (f, wt) = r.readTag();
      if (f == 2) {
        (fc, val, lbl) = _decodeTextFieldStatus(r.readBytes());
      } else {
        r.skipField(wt);
      }
    }
    return AtvImeState(
      fieldCounter: fc,
      fieldValue: val,
      fieldLabel: lbl,
      showKeyboard: true,
    );
  }

  static AtvImeState _decodeImeBatchEdit(Uint8List bytes) {
    final r = ProtoReader(bytes);
    var ic = 0;
    var fc = 0;
    while (!r.isAtEnd) {
      final (f, wt) = r.readTag();
      switch (f) {
        case 1:
          ic = r.readVarint();
        case 2:
          fc = r.readVarint();
        default:
          r.skipField(wt);
      }
    }
    return AtvImeState(imeCounter: ic, fieldCounter: fc);
  }

  static (int counter, String value, String label) _decodeTextFieldStatus(
    Uint8List bytes,
  ) {
    final r = ProtoReader(bytes);
    var counter = 0;
    var value = '';
    var label = '';
    while (!r.isAtEnd) {
      final (f, wt) = r.readTag();
      switch (f) {
        case 1:
          counter = r.readVarint();
        case 2:
          value = r.readString();
        case 6:
          label = r.readString();
        default:
          r.skipField(wt);
      }
    }
    return (counter, value, label);
  }
}

final class DecodedRemoteMessage {
  const DecodedRemoteMessage({
    this.configure,
    this.setActive,
    this.pingVal1,
    this.started,
    this.volume,
    this.ime,
    this.errorText,
  });

  final AtvConfigure? configure;
  final int? setActive;
  final int? pingVal1;
  final bool? started;
  final AtvVolumeInfo? volume;
  final AtvImeState? ime;
  final String? errorText;
}

Uint8List? _decodeSingleBytesField(Uint8List bytes, int targetField) {
  final r = ProtoReader(bytes);
  while (!r.isAtEnd) {
    final (f, wt) = r.readTag();
    if (f == targetField) return r.readBytes();
    r.skipField(wt);
  }
  return null;
}

int _decodeSingleIntField(Uint8List bytes, int targetField) {
  final r = ProtoReader(bytes);
  while (!r.isAtEnd) {
    final (f, wt) = r.readTag();
    if (f == targetField) return r.readVarint();
    r.skipField(wt);
  }
  return 0;
}
