import 'dart:convert';
import 'dart:typed_data';

import 'adb_stream.dart';

/// File metadata returned by ADB `sync:STAT`.
final class AdbFileStat {
  const AdbFileStat({
    required this.mode,
    required this.size,
    required this.mtime,
  });

  final int mode;
  final int size;
  final int mtime;

  bool get exists => mode != 0 || size != 0 || mtime != 0;
}

/// Client for ADB `sync:` protocol (STAT, SEND/DATA/DONE, RECV, QUIT).
final class AdbSyncClient {
  AdbSyncClient(this._stream) : _reader = AdbStreamReader(_stream);

  static const int _maxChunk = 65536;

  final AdbStream _stream;
  final AdbStreamReader _reader;
  bool _closed = false;

  /// Queries file status for [remotePath].
  Future<AdbFileStat> stat(String remotePath) async {
    await _sendRequest('STAT', utf8.encode(remotePath));
    final tag = ascii.decode(await _reader.readExact(4));
    if (tag != 'STAT') {
      throw FormatException('Unexpected STAT response tag: $tag');
    }
    final mode = await _reader.readUint32(Endian.little);
    final size = await _reader.readUint32(Endian.little);
    final mtime = await _reader.readUint32(Endian.little);
    return AdbFileStat(mode: mode, size: size, mtime: mtime);
  }

  /// Uploads [bytes] to [remotePath] with POSIX [mode] (default `0100644`).
  Future<void> push(
    String remotePath,
    Uint8List bytes, {
    int mode = 0x81A4,
    int? mtimeSeconds,
    void Function(int sent, int total)? onProgress,
  }) async {
    final spec = utf8.encode('$remotePath,$mode');
    await _sendRequest('SEND', spec);

    var offset = 0;
    while (offset < bytes.length) {
      final end =
          (offset + _maxChunk < bytes.length) ? offset + _maxChunk : bytes.length;
      final chunk = Uint8List.sublistView(bytes, offset, end);
      await _sendRequest('DATA', chunk);
      offset = end;
      onProgress?.call(offset, bytes.length);
    }

    final mtime = mtimeSeconds ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000);
    await _sendTagAndInt('DONE', mtime);

    final status = ascii.decode(await _reader.readExact(4));
    final len = await _reader.readUint32(Endian.little);
    if (status == 'OKAY') {
      if (len > 0) await _reader.readExact(len);
      return;
    }
    if (status == 'FAIL') {
      final msg = utf8.decode(await _reader.readExact(len), allowMalformed: true);
      throw StateError('ADB sync push failed: $msg');
    }
    throw FormatException('Unexpected ADB sync DONE response: $status');
  }

  /// Downloads [remotePath] from the device.
  Future<Uint8List> pull(
    String remotePath, {
    void Function(int received)? onProgress,
  }) async {
    await _sendRequest('RECV', utf8.encode(remotePath));
    final builder = BytesBuilder(copy: false);
    while (true) {
      final tag = ascii.decode(await _reader.readExact(4));
      final len = await _reader.readUint32(Endian.little);
      if (tag == 'DATA') {
        final chunk = await _reader.readExact(len);
        builder.add(chunk);
        onProgress?.call(builder.length);
      } else if (tag == 'DONE') {
        return builder.toBytes();
      } else if (tag == 'FAIL') {
        final msg = utf8.decode(await _reader.readExact(len), allowMalformed: true);
        throw StateError('ADB sync pull failed: $msg');
      } else {
        throw FormatException('Unexpected ADB sync RECV tag: $tag');
      }
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      if (!_stream.isClosed) {
        await _sendTagAndInt('QUIT', 0);
      }
    } catch (_) {
      // Best-effort QUIT.
    }
    await _reader.dispose();
    await _stream.close();
  }

  Future<void> _sendRequest(String tag, List<int> payload) async {
    final msg = Uint8List(8 + payload.length);
    msg.setRange(0, 4, ascii.encode(tag));
    ByteData.sublistView(msg, 4, 8).setUint32(0, payload.length, Endian.little);
    if (payload.isNotEmpty) {
      msg.setRange(8, msg.length, payload);
    }
    await _stream.write(msg);
  }

  Future<void> _sendTagAndInt(String tag, int value) async {
    final msg = Uint8List(8);
    msg.setRange(0, 4, ascii.encode(tag));
    ByteData.sublistView(msg, 4, 8).setUint32(0, value, Endian.little);
    await _stream.write(msg);
  }
}
