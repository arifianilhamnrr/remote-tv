import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:adb_dart/adb_dart.dart';

import 'scrcpy_options.dart';

/// Event emitted from the scrcpy video socket.
sealed class ScrcpyVideoEvent {
  const ScrcpyVideoEvent();
}

/// Handshake metadata: device name + negotiated codec.
final class ScrcpyVideoHeader extends ScrcpyVideoEvent {
  const ScrcpyVideoHeader({
    required this.deviceName,
    required this.codecId,
    this.codec,
  });

  final String deviceName;
  final int codecId;
  final ScrcpyVideoCodec? codec;
}

/// Resolution / session reset update (`writeSessionMeta` in scrcpy 5.0.1,
/// or legacy initial header width/height in scrcpy 2.x/3.x).
final class ScrcpyVideoConfig extends ScrcpyVideoEvent {
  const ScrcpyVideoConfig({
    required this.width,
    required this.height,
    required this.reset,
  });

  final int width;
  final int height;
  final bool reset;
}

/// Single encoded video packet (NAL units for H.264/H.265 or OBU for AV1).
final class ScrcpyVideoFrame extends ScrcpyVideoEvent {
  const ScrcpyVideoFrame({
    required this.ptsUs,
    required this.isConfig,
    required this.isKeyFrame,
    required this.data,
  });

  final int ptsUs;
  final bool isConfig;
  final bool isKeyFrame;
  final Uint8List data;
}

/// Parses scrcpy video socket stream (compatible with scrcpy 5.0.1 and 2.x/3.x).
final class ScrcpyVideoStreamParser {
  ScrcpyVideoStreamParser(
    AdbStream stream, {
    this.expectDummyByte = true,
    this.expectDeviceMeta = true,
  }) : _reader = AdbStreamReader(stream);

  final AdbStreamReader _reader;
  final bool expectDummyByte;
  final bool expectDeviceMeta;

  static const int _flagSessionBit = 0x80000000;
  static const int _flagConfigBit = 0x40000000;
  static const int _flagKeyFrameBit = 0x20000000;

  /// Yields header, session config (width/height), and encoded video packets.
  Stream<ScrcpyVideoEvent> events() async* {
    try {
      if (expectDummyByte) {
        final dummy = await _reader.readUint8();
        if (dummy != 0) {
          throw FormatException('Expected scrcpy dummy byte 0x00, got 0x${dummy.toRadixString(16)}');
        }
      }

      var deviceName = '';
      if (expectDeviceMeta) {
        final nameBytes = await _reader.readExact(64);
        final nul = nameBytes.indexOf(0);
        final slice = nul >= 0 ? nameBytes.sublist(0, nul) : nameBytes;
        deviceName = utf8.decode(slice, allowMalformed: true).trim();
      }

      final codecId = await _reader.readUint32(Endian.big);
      yield ScrcpyVideoHeader(
        deviceName: deviceName,
        codecId: codecId,
        codec: ScrcpyVideoCodec.fromId(codecId),
      );

      // Peek/read the next 8 bytes to distinguish scrcpy 5.0.1 session meta
      // (PACKET_FLAG_SESSION on bit 63) vs scrcpy 2.x/3.x initial (width, height).
      final first8 = await _reader.readExact(8);
      final bd8 = ByteData.sublistView(first8);
      final word0 = bd8.getUint32(0, Endian.big);
      final word1 = bd8.getUint32(4, Endian.big);

      if ((word0 & _flagSessionBit) != 0) {
        // scrcpy 5.0.1 writeSessionMeta: [flags(4B)][width(4B)][height(4B)]
        final height = await _reader.readUint32(Endian.big);
        yield ScrcpyVideoConfig(
          width: word1,
          height: height,
          reset: (word0 & 1) != 0,
        );
      } else if (word0 > 0 && word0 < 16384 && word1 > 0 && word1 < 16384) {
        // scrcpy 2.x/3.x legacy header: [width(4B)][height(4B)] already read!
        yield ScrcpyVideoConfig(width: word0, height: word1, reset: true);
      } else {
        // Fallback: treat first8 as a regular packet header high64 + read size(4B).
        final packetSize = await _reader.readUint32(Endian.big);
        final payload = await _reader.readExact(packetSize);
        yield _buildFrame(word0, word1, payload);
      }

      while (true) {
        final header = await _reader.readExact(12);
        final bd = ByteData.sublistView(header);
        final high32 = bd.getUint32(0, Endian.big);
        final low32 = bd.getUint32(4, Endian.big);
        final third32 = bd.getUint32(8, Endian.big);

        if ((high32 & _flagSessionBit) != 0) {
          yield ScrcpyVideoConfig(
            width: low32,
            height: third32,
            reset: (high32 & 1) != 0,
          );
          continue;
        }

        final payload = await _reader.readExact(third32);
        yield _buildFrame(high32, low32, payload);
      }
    } on StateError {
      // Stream reached clean EOF when session closed.
    } finally {
      await _reader.dispose();
    }
  }

  ScrcpyVideoFrame _buildFrame(int high32, int low32, Uint8List payload) {
    final isConfig = (high32 & _flagConfigBit) != 0;
    final isKeyFrame = (high32 & _flagKeyFrameBit) != 0;
    final ptsUs = ((high32 & 0x1FFFFFFF) << 32) | low32;
    return ScrcpyVideoFrame(
      ptsUs: ptsUs,
      isConfig: isConfig,
      isKeyFrame: isKeyFrame,
      data: payload,
    );
  }
}
