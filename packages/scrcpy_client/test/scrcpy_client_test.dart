import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:adb_dart/adb_dart.dart';
import 'package:scrcpy_client/scrcpy_client.dart';
import 'package:test/test.dart';

void main() {
  group('ScrcpyOptions', () {
    test('builds scrcpy 5.0.1 server command', () {
      final opts = ScrcpyOptions(
        scid: 0x00abcdef,
        maxSize: 1280,
        videoBitRate: 8000000,
        maxFps: 60,
      );
      final cmd = opts.buildServerCommand();
      expect(cmd, contains('CLASSPATH=/data/local/tmp/scrcpy-server.jar'));
      expect(cmd, contains('com.genymobile.scrcpy.Server 5.0.1'));
      expect(cmd, contains('scid=00abcdef'));
      expect(cmd, contains('tunnel_forward=true'));
      expect(cmd, contains('video_codec=h264'));
      expect(cmd, contains('max_size=1280'));
    });
  });

  group('ScrcpyVideoStreamParser', () {
    test('parses scrcpy 5.0.1 header + session meta + config + keyframe + dynamic resize', () async {
      late Future<void> Function(Uint8List) onWrite;
      late Future<void> Function() onClose;
      onWrite = (_) async {};
      onClose = () async {};

      final stream = AdbStream(localId: 1, onWrite: onWrite, onClose: onClose);
      stream.markOpened(10);

      final parser = ScrcpyVideoStreamParser(stream);
      final eventsFuture = parser.events().toList();

      // 1. Dummy byte
      stream.addIncoming(Uint8List.fromList([0x00]));
      // 2. 64-byte device name
      final nameBuf = Uint8List(64);
      final nameBytes = utf8.encode('LivingRoomTV');
      nameBuf.setRange(0, nameBytes.length, nameBytes);
      stream.addIncoming(nameBuf);
      // 3. 4-byte codec ID ('h264' = 0x68323634)
      stream.addIncoming(Uint8List.fromList([0x68, 0x32, 0x36, 0x34]));
      // 4. scrcpy 5.0.1 writeSessionMeta: [0x80000001][1920][1080]
      final meta = ByteData(12);
      meta.setUint32(0, 0x80000001, Endian.big);
      meta.setUint32(4, 1920, Endian.big);
      meta.setUint32(8, 1080, Endian.big);
      stream.addIncoming(meta.buffer.asUint8List());

      // 5. Config packet (SPS/PPS): flag bit 62 (0x40000000)
      final cfgPayload = Uint8List.fromList([0x00, 0x00, 0x00, 0x01, 0x67, 0x42]);
      final cfgHdr = ByteData(12);
      cfgHdr.setUint32(0, 0x40000000, Endian.big);
      cfgHdr.setUint32(4, 0, Endian.big);
      cfgHdr.setUint32(8, cfgPayload.length, Endian.big);
      stream.addIncoming(Uint8List.fromList([...cfgHdr.buffer.asUint8List(), ...cfgPayload]));

      // 6. Keyframe packet: flag bit 61 (0x20000000), pts = 16666 us
      final kfPayload = Uint8List.fromList([0x00, 0x00, 0x00, 0x01, 0x65, 0x88]);
      final kfHdr = ByteData(12);
      kfHdr.setUint32(0, 0x20000000, Endian.big);
      kfHdr.setUint32(4, 16666, Endian.big);
      kfHdr.setUint32(8, kfPayload.length, Endian.big);
      stream.addIncoming(Uint8List.fromList([...kfHdr.buffer.asUint8List(), ...kfPayload]));

      // 7. Mid-stream resolution update (e.g. 1280x720)
      final resize = ByteData(12);
      resize.setUint32(0, 0x80000000, Endian.big);
      resize.setUint32(4, 1280, Endian.big);
      resize.setUint32(8, 720, Endian.big);
      stream.addIncoming(resize.buffer.asUint8List());

      stream.markClosed();
      final events = await eventsFuture;

      expect(events, hasLength(5));
      final hdr = events[0] as ScrcpyVideoHeader;
      expect(hdr.deviceName, 'LivingRoomTV');
      expect(hdr.codec, ScrcpyVideoCodec.h264);

      final cfg1 = events[1] as ScrcpyVideoConfig;
      expect(cfg1.width, 1920);
      expect(cfg1.height, 1080);
      expect(cfg1.reset, isTrue);

      final f1 = events[2] as ScrcpyVideoFrame;
      expect(f1.isConfig, isTrue);
      expect(f1.isKeyFrame, isFalse);
      expect(f1.data, orderedEquals(cfgPayload));

      final f2 = events[3] as ScrcpyVideoFrame;
      expect(f2.isConfig, isFalse);
      expect(f2.isKeyFrame, isTrue);
      expect(f2.ptsUs, 16666);

      final cfg2 = events[4] as ScrcpyVideoConfig;
      expect(cfg2.width, 1280);
      expect(cfg2.height, 720);
      expect(cfg2.reset, isFalse);
    });

    test('parses legacy scrcpy 2.x/3.x initial width/height header', () async {
      final stream = AdbStream(
        localId: 1,
        onWrite: (_) async {},
        onClose: () async {},
      )..markOpened(10);

      final parser = ScrcpyVideoStreamParser(
        stream,
        expectDummyByte: false,
        expectDeviceMeta: false,
      );
      final eventsFuture = parser.events().toList();

      final hdr = ByteData(12);
      hdr.setUint32(0, ScrcpyVideoCodec.h264.codecId, Endian.big);
      hdr.setUint32(4, 1280, Endian.big);
      hdr.setUint32(8, 720, Endian.big);
      stream.addIncoming(hdr.buffer.asUint8List());
      stream.markClosed();

      final events = await eventsFuture;
      expect(events, hasLength(2));
      expect((events[1] as ScrcpyVideoConfig).width, 1280);
      expect((events[1] as ScrcpyVideoConfig).height, 720);
    });
  });

  group('ScrcpyControlEncoder & ScrcpyDeviceMessageParser', () {
    test('encodes touch, keycode, scroll, and clipboard frames', () {
      final key = ScrcpyControlEncoder.injectKeycode(
        action: ScrcpyInputAction.down,
        keycode: 23,
      );
      expect(key.length, 14);
      expect(key[0], ScrcpyControlType.injectKeycode);
      expect(ByteData.sublistView(key).getInt32(2, Endian.big), 23);

      final touch = ScrcpyControlEncoder.injectTouch(
        action: ScrcpyInputAction.down,
        pointerId: 1,
        x: 640,
        y: 360,
        screenWidth: 1280,
        screenHeight: 720,
      );
      expect(touch.length, 32);
      expect(touch[0], ScrcpyControlType.injectTouchEvent);
      expect(ByteData.sublistView(touch).getInt32(10, Endian.big), 640);
      expect(ByteData.sublistView(touch).getUint16(18, Endian.big), 1280);

      final scroll = ScrcpyControlEncoder.injectScroll(
        x: 100,
        y: 200,
        screenWidth: 1280,
        screenHeight: 720,
        horizontalScroll: 0.0,
        verticalScroll: -0.5,
      );
      expect(scroll.length, 21);
      expect(ByteData.sublistView(scroll).getInt16(15, Endian.big), -16384);
    });

    test('parses clipboard and ack messages across split chunks', () {
      final parser = ScrcpyDeviceMessageParser();
      final text = utf8.encode('https://youtu.be/dQw4w9WgXcQ');
      final msg1 = Uint8List(5 + text.length);
      msg1[0] = 0;
      ByteData.sublistView(msg1, 1, 5).setUint32(0, text.length, Endian.big);
      msg1.setRange(5, msg1.length, text);

      final msg2 = Uint8List(9);
      msg2[0] = 1;
      ByteData.sublistView(msg2, 1, 9).setUint64(0, 42, Endian.big);

      final combined = Uint8List.fromList([...msg1, ...msg2]);
      final parsed = <ScrcpyDeviceMessage>[
        ...parser.add(Uint8List.sublistView(combined, 0, 7)),
        ...parser.add(Uint8List.sublistView(combined, 7)),
      ];

      expect(parsed, hasLength(2));
      expect((parsed[0] as ScrcpyClipboardMessage).text, 'https://youtu.be/dQw4w9WgXcQ');
      expect((parsed[1] as ScrcpyAckClipboardMessage).sequence, 42);
    });
  });
}
