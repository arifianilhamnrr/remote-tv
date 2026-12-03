import 'dart:convert';
import 'dart:typed_data';

/// scrcpy 5.0.1 control message type IDs.
abstract final class ScrcpyControlType {
  static const int injectKeycode = 0;
  static const int injectText = 1;
  static const int injectTouchEvent = 2;
  static const int injectScrollEvent = 3;
  static const int backOrScreenOn = 4;
  static const int expandNotificationPanel = 5;
  static const int expandSettingsPanel = 6;
  static const int collapsePanels = 7;
  static const int getClipboard = 8;
  static const int setClipboard = 9;
  static const int setDisplayPower = 10;
  static const int rotateDevice = 11;
  static const int startApp = 16;
  static const int resetVideo = 17;
}

/// Android `MotionEvent` / `KeyEvent` actions used by scrcpy.
abstract final class ScrcpyInputAction {
  static const int down = 0;
  static const int up = 1;
  static const int move = 2;
}

/// Copy key option for `TYPE_GET_CLIPBOARD`.
abstract final class ScrcpyCopyKey {
  static const int none = 0;
  static const int copy = 1;
  static const int cut = 2;
}

/// Device-to-client message emitted by scrcpy-server over the control socket.
sealed class ScrcpyDeviceMessage {
  const ScrcpyDeviceMessage();
}

final class ScrcpyClipboardMessage extends ScrcpyDeviceMessage {
  const ScrcpyClipboardMessage(this.text);
  final String text;
}

final class ScrcpyAckClipboardMessage extends ScrcpyDeviceMessage {
  const ScrcpyAckClipboardMessage(this.sequence);
  final int sequence;
}

/// Binary serializer for scrcpy control protocol messages.
abstract final class ScrcpyControlEncoder {
  static const int _maxTextBytes = 300;
  static const int _maxClipboardBytes = 262144 - 14;

  static Uint8List injectKeycode({
    required int action,
    required int keycode,
    int repeat = 0,
    int metaState = 0,
  }) {
    final out = Uint8List(14);
    out[0] = ScrcpyControlType.injectKeycode;
    out[1] = action & 0xFF;
    final bd = ByteData.sublistView(out);
    bd.setInt32(2, keycode, Endian.big);
    bd.setInt32(6, repeat, Endian.big);
    bd.setInt32(10, metaState, Endian.big);
    return out;
  }

  static Uint8List injectText(String text) {
    var utf8Bytes = utf8.encode(text);
    if (utf8Bytes.length > _maxTextBytes) {
      utf8Bytes = utf8Bytes.sublist(0, _maxTextBytes);
    }
    final out = Uint8List(5 + utf8Bytes.length);
    out[0] = ScrcpyControlType.injectText;
    ByteData.sublistView(out).setInt32(1, utf8Bytes.length, Endian.big);
    out.setRange(5, out.length, utf8Bytes);
    return out;
  }

  static Uint8List injectTouch({
    required int action,
    required int pointerId,
    required int x,
    required int y,
    required int screenWidth,
    required int screenHeight,
    double pressure = 1.0,
    int actionButton = 1,
    int buttons = 1,
  }) {
    final out = Uint8List(32);
    out[0] = ScrcpyControlType.injectTouchEvent;
    out[1] = action & 0xFF;
    final bd = ByteData.sublistView(out);
    bd.setUint64(2, pointerId, Endian.big);
    bd.setInt32(10, x, Endian.big);
    bd.setInt32(14, y, Endian.big);
    bd.setUint16(18, screenWidth.clamp(0, 0xFFFF), Endian.big);
    bd.setUint16(20, screenHeight.clamp(0, 0xFFFF), Endian.big);
    final pressureFp = (pressure.clamp(0.0, 1.0) * 0xFFFF).round().clamp(0, 0xFFFF);
    bd.setUint16(22, pressureFp, Endian.big);
    bd.setInt32(24, actionButton, Endian.big);
    bd.setInt32(28, buttons, Endian.big);
    return out;
  }

  static Uint8List injectScroll({
    required int x,
    required int y,
    required int screenWidth,
    required int screenHeight,
    required double horizontalScroll,
    required double verticalScroll,
    int buttons = 0,
  }) {
    final out = Uint8List(21);
    out[0] = ScrcpyControlType.injectScrollEvent;
    final bd = ByteData.sublistView(out);
    bd.setInt32(1, x, Endian.big);
    bd.setInt32(5, y, Endian.big);
    bd.setUint16(9, screenWidth.clamp(0, 0xFFFF), Endian.big);
    bd.setUint16(11, screenHeight.clamp(0, 0xFFFF), Endian.big);
    // scrcpy i16 fixed point in [-1.0, 1.0) scaled by 32768 (clamped to [-32768, 32767]).
    final hFp = (horizontalScroll.clamp(-1.0, 1.0) * 32768).round().clamp(-32768, 32767);
    final vFp = (verticalScroll.clamp(-1.0, 1.0) * 32768).round().clamp(-32768, 32767);
    bd.setInt16(13, hFp, Endian.big);
    bd.setInt16(15, vFp, Endian.big);
    bd.setInt32(17, buttons, Endian.big);
    return out;
  }

  static Uint8List backOrScreenOn({required int action}) =>
      Uint8List.fromList([ScrcpyControlType.backOrScreenOn, action & 0xFF]);

  static Uint8List expandNotificationPanel() =>
      Uint8List.fromList([ScrcpyControlType.expandNotificationPanel]);

  static Uint8List expandSettingsPanel() =>
      Uint8List.fromList([ScrcpyControlType.expandSettingsPanel]);

  static Uint8List collapsePanels() =>
      Uint8List.fromList([ScrcpyControlType.collapsePanels]);

  static Uint8List getClipboard({int copyKey = ScrcpyCopyKey.none}) =>
      Uint8List.fromList([ScrcpyControlType.getClipboard, copyKey & 0xFF]);

  static Uint8List setClipboard(
    String text, {
    int sequence = 0,
    bool paste = false,
  }) {
    var utf8Bytes = utf8.encode(text);
    if (utf8Bytes.length > _maxClipboardBytes) {
      utf8Bytes = utf8Bytes.sublist(0, _maxClipboardBytes);
    }
    final out = Uint8List(14 + utf8Bytes.length);
    out[0] = ScrcpyControlType.setClipboard;
    final bd = ByteData.sublistView(out);
    bd.setUint64(1, sequence, Endian.big);
    out[9] = paste ? 1 : 0;
    bd.setInt32(10, utf8Bytes.length, Endian.big);
    out.setRange(14, out.length, utf8Bytes);
    return out;
  }

  static Uint8List setDisplayPower({required bool on}) =>
      Uint8List.fromList([ScrcpyControlType.setDisplayPower, on ? 1 : 0]);

  static Uint8List rotateDevice() =>
      Uint8List.fromList([ScrcpyControlType.rotateDevice]);

  static Uint8List resetVideo() =>
      Uint8List.fromList([ScrcpyControlType.resetVideo]);

  static Uint8List startApp(String packageName) {
    var utf8Bytes = utf8.encode(packageName);
    if (utf8Bytes.length > 255) {
      utf8Bytes = utf8Bytes.sublist(0, 255);
    }
    final out = Uint8List(2 + utf8Bytes.length);
    out[0] = ScrcpyControlType.startApp;
    out[1] = utf8Bytes.length;
    out.setRange(2, out.length, utf8Bytes);
    return out;
  }
}

/// Incremental parser for scrcpy device-to-client messages on the control socket.
final class ScrcpyDeviceMessageParser {
  final BytesBuilder _buffer = BytesBuilder(copy: false);

  List<ScrcpyDeviceMessage> add(Uint8List chunk) {
    if (chunk.isEmpty) return const [];
    _buffer.add(chunk);
    final bytes = _buffer.toBytes();
    final out = <ScrcpyDeviceMessage>[];
    var offset = 0;

    while (offset < bytes.length) {
      final type = bytes[offset];
      if (type == 0) {
        // Clipboard text: type(1) + len(4) + utf8(len)
        if (bytes.length - offset < 5) break;
        final len = ByteData.sublistView(bytes, offset + 1, offset + 5)
            .getUint32(0, Endian.big);
        if (bytes.length - offset < 5 + len) break;
        final text = utf8.decode(
          Uint8List.sublistView(bytes, offset + 5, offset + 5 + len),
          allowMalformed: true,
        );
        out.add(ScrcpyClipboardMessage(text));
        offset += 5 + len;
      } else if (type == 1) {
        // Ack clipboard: type(1) + sequence(8)
        if (bytes.length - offset < 9) break;
        final seq = ByteData.sublistView(bytes, offset + 1, offset + 9)
            .getUint64(0, Endian.big);
        out.add(ScrcpyAckClipboardMessage(seq));
        offset += 9;
      } else {
        throw FormatException('Unknown scrcpy device message type: $type');
      }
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
