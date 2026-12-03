import 'dart:convert';
import 'dart:typed_data';

/// ADB protocol command identifiers (4-byte ASCII little-endian uint32).
abstract final class AdbCommand {
  static const int sync = 0x434e5953; // SYNC
  static const int cnxn = 0x4e584e43; // CNXN
  static const int auth = 0x48545541; // AUTH
  static const int open = 0x4e45504f; // OPEN
  static const int okay = 0x59414b4f; // OKAY
  static const int clse = 0x45534c43; // CLSE
  static const int wrte = 0x45545257; // WRTE
  static const int stls = 0x534c5453; // STLS

  static String nameOf(int cmd) {
    final bytes = Uint8List(4);
    ByteData.sublistView(bytes).setUint32(0, cmd, Endian.little);
    return ascii.decode(bytes, allowInvalid: true);
  }
}

/// ADB authentication types for AUTH packets.
abstract final class AdbAuthType {
  static const int token = 1;
  static const int signature = 2;
  static const int rsaPublicKey = 3;
}

/// ADB protocol constants.
abstract final class AdbConstants {
  static const int versionV1 = 0x01000000;
  static const int versionSkipChecksum = 0x01000001;
  static const int defaultMaxData = 1024 * 1024;
  static const int headerLength = 24;
  static const int defaultPort = 5555;
  static const String defaultBanner =
      'host::features=shell_v2,cmd,stat_v2,ls_v2,fixed_push_mkdir,abb_exec';
}

/// Low-level ADB transport packet (24-byte header + payload).
final class AdbPacket {
  AdbPacket({
    required this.command,
    required this.arg0,
    required this.arg1,
    Uint8List? data,
  }) : data = data ?? Uint8List(0);

  final int command;
  final int arg0;
  final int arg1;
  final Uint8List data;

  /// ADB checksum is the unsigned 32-bit sum of payload bytes.
  static int computeChecksum(Uint8List payload) {
    var sum = 0;
    for (var i = 0; i < payload.length; i++) {
      sum = (sum + payload[i]) & 0xFFFFFFFF;
    }
    return sum;
  }

  /// Encodes this packet into wire bytes.
  Uint8List encode({bool includeChecksum = true}) {
    final out = Uint8List(AdbConstants.headerLength + data.length);
    final header = ByteData.sublistView(out, 0, AdbConstants.headerLength);
    final checksum = includeChecksum ? computeChecksum(data) : 0;
    header.setUint32(0, command, Endian.little);
    header.setUint32(4, arg0, Endian.little);
    header.setUint32(8, arg1, Endian.little);
    header.setUint32(12, data.length, Endian.little);
    header.setUint32(16, checksum, Endian.little);
    header.setUint32(20, command ^ 0xFFFFFFFF, Endian.little);
    if (data.isNotEmpty) {
      out.setRange(AdbConstants.headerLength, out.length, data);
    }
    return out;
  }

  @override
  String toString() =>
      'AdbPacket(${AdbCommand.nameOf(command)}, arg0=$arg0, arg1=$arg1, len=${data.length})';
}

/// Incremental frame decoder for incoming ADB packets over a TCP byte stream.
final class AdbPacketDecoder {
  final BytesBuilder _buffer = BytesBuilder(copy: false);

  /// Feeds incoming TCP chunk and returns any complete decoded packets.
  List<AdbPacket> add(Uint8List chunk) {
    if (chunk.isEmpty) return const [];
    _buffer.add(chunk);

    final packets = <AdbPacket>[];
    final bytes = _buffer.toBytes();
    var offset = 0;

    while (bytes.length - offset >= AdbConstants.headerLength) {
      final header = ByteData.sublistView(
        bytes,
        offset,
        offset + AdbConstants.headerLength,
      );
      final command = header.getUint32(0, Endian.little);
      final arg0 = header.getUint32(4, Endian.little);
      final arg1 = header.getUint32(8, Endian.little);
      final dataLen = header.getUint32(12, Endian.little);
      final magic = header.getUint32(20, Endian.little);

      if (magic != (command ^ 0xFFFFFFFF)) {
        throw FormatException(
          'Invalid ADB packet magic: cmd=0x${command.toRadixString(16)} '
          'magic=0x${magic.toRadixString(16)}',
        );
      }

      final totalLen = AdbConstants.headerLength + dataLen;
      if (bytes.length - offset < totalLen) {
        break;
      }

      final payload = dataLen == 0
          ? Uint8List(0)
          : Uint8List.fromList(
              bytes.sublist(offset + AdbConstants.headerLength, offset + totalLen),
            );
      packets.add(
        AdbPacket(command: command, arg0: arg0, arg1: arg1, data: payload),
      );
      offset += totalLen;
    }

    if (offset > 0) {
      _buffer.clear();
      if (offset < bytes.length) {
        _buffer.add(Uint8List.sublistView(bytes, offset));
      }
    }

    return packets;
  }
}

/// Packet IDs for ADB `shell,v2` streams.
abstract final class ShellV2PacketId {
  static const int stdin = 0;
  static const int stdout = 1;
  static const int stderr = 2;
  static const int exit = 3;
  static const int closeStdin = 4;
  static const int windowSizeChange = 5;
  static const int invalid = 255;
}

/// Decoded frame from an ADB `shell,v2` stream.
final class ShellV2Packet {
  const ShellV2Packet(this.id, this.payload);

  final int id;
  final Uint8List payload;

  static Uint8List encode(int id, Uint8List payload) {
    final out = Uint8List(5 + payload.length);
    out[0] = id;
    ByteData.sublistView(out, 1, 5).setUint32(0, payload.length, Endian.little);
    out.setRange(5, out.length, payload);
    return out;
  }
}

/// Incremental decoder for `shell,v2` framing (1-byte ID + 4-byte LE length).
final class ShellV2Decoder {
  final BytesBuilder _buffer = BytesBuilder(copy: false);

  List<ShellV2Packet> add(Uint8List chunk) {
    if (chunk.isEmpty) return const [];
    _buffer.add(chunk);
    final bytes = _buffer.toBytes();
    final out = <ShellV2Packet>[];
    var offset = 0;

    while (bytes.length - offset >= 5) {
      final id = bytes[offset];
      final len = ByteData.sublistView(
        bytes,
        offset + 1,
        offset + 5,
      ).getUint32(0, Endian.little);
      if (bytes.length - offset < 5 + len) break;
      final payload = len == 0
          ? Uint8List(0)
          : Uint8List.fromList(bytes.sublist(offset + 5, offset + 5 + len));
      out.add(ShellV2Packet(id, payload));
      offset += 5 + len;
    }

    if (offset > 0) {
      _buffer.clear();
      if (offset < bytes.length) {
        _buffer.add(Uint8List.sublistView(bytes, offset));
      }
    }
    return out;
  }
}
