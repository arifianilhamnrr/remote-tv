import 'dart:async';
import 'dart:typed_data';

/// Bidirectional multiplexed stream over an [AdbConnection].
final class AdbStream {
  AdbStream({
    required this.localId,
    required Future<void> Function(Uint8List data) onWrite,
    required Future<void> Function() onClose,
  })  : _onWrite = onWrite,
        _onClose = onClose;

  final int localId;
  int? remoteId;

  final Future<void> Function(Uint8List data) _onWrite;
  final Future<void> Function() _onClose;

  final StreamController<Uint8List> _incoming = StreamController<Uint8List>();
  final Completer<void> _openCompleter = Completer<void>();
  Completer<void>? _ackCompleter;
  Future<void> _writeLock = Future<void>.value();
  bool _closed = false;

  /// Stream of raw data chunks received from the remote endpoint.
  Stream<Uint8List> get stream => _incoming.stream;

  bool get isClosed => _closed;

  Future<void> get opened => _openCompleter.future;

  void markOpened(int remoteStreamId) {
    remoteId = remoteStreamId;
    if (!_openCompleter.isCompleted) {
      _openCompleter.complete();
    }
  }

  void markOpenFailed(Object error) {
    if (!_openCompleter.isCompleted) {
      _openCompleter.completeError(error);
    }
    markClosed();
  }

  void addIncoming(Uint8List data) {
    if (!_closed && !_incoming.isClosed) {
      _incoming.add(data);
    }
  }

  void notifyAck() {
    final ack = _ackCompleter;
    _ackCompleter = null;
    if (ack != null && !ack.isCompleted) {
      ack.complete();
    }
  }

  void markClosed([Object? error]) {
    if (_closed) return;
    _closed = true;
    final ack = _ackCompleter;
    _ackCompleter = null;
    if (ack != null && !ack.isCompleted) {
      ack.completeError(error ?? StateError('ADB stream closed'));
    }
    if (!_openCompleter.isCompleted) {
      _openCompleter.completeError(error ?? StateError('ADB stream closed before open'));
    }
    if (!_incoming.isClosed) {
      if (error != null) {
        _incoming.addError(error);
      }
      unawaited(_incoming.close());
    }
  }

  /// Writes [data] over this stream, waiting for ADB `OKAY` flow control ack.
  Future<void> write(Uint8List data) {
    if (_closed) return Future<void>.error(StateError('Cannot write to closed ADB stream'));
    final next = _writeLock.then((_) {
      if (_closed) throw StateError('Cannot write to closed ADB stream');
      return _onWrite(data);
    });
    _writeLock = next.catchError((Object _) {});
    return next;
  }

  /// Waits for `OKAY` before allowing the next write (managed by connection).
  Completer<void> prepareAck() {
    final completer = Completer<void>();
    _ackCompleter = completer;
    return completer;
  }

  Future<void> close() async {
    if (_closed) return;
    await _onClose();
    markClosed();
  }
}

/// Buffered binary reader over an [AdbStream] for protocols like `sync:` and `scrcpy`.
final class AdbStreamReader {
  AdbStreamReader(AdbStream stream) {
    _subscription = stream.stream.listen(
      (chunk) {
        _buffer.addAll(chunk);
        _flushWaiters();
      },
      onError: (Object error, StackTrace st) {
        _error = error;
        _eof = true;
        _flushWaiters(error, st);
      },
      onDone: () {
        _eof = true;
        _flushWaiters();
      },
    );
  }

  late final StreamSubscription<Uint8List> _subscription;
  final List<int> _buffer = <int>[];
  final List<_ReadWaiter> _waiters = <_ReadWaiter>[];
  bool _eof = false;
  Object? _error;

  Future<Uint8List> readExact(int length) {
    if (length == 0) return Future<Uint8List>.value(Uint8List(0));
    if (_buffer.length >= length) {
      final out = Uint8List.fromList(_buffer.sublist(0, length));
      _buffer.removeRange(0, length);
      return Future<Uint8List>.value(out);
    }
    if (_error != null) return Future<Uint8List>.error(_error!);
    if (_eof) {
      return Future<Uint8List>.error(
        StateError('Unexpected EOF while reading $length bytes (had ${_buffer.length})'),
      );
    }
    final completer = Completer<Uint8List>();
    _waiters.add(_ReadWaiter(length, completer));
    return completer.future;
  }

  Future<int> readUint8() async => (await readExact(1))[0];

  Future<int> readUint16([Endian endian = Endian.big]) async {
    final b = await readExact(2);
    return ByteData.sublistView(b).getUint16(0, endian);
  }

  Future<int> readUint32([Endian endian = Endian.big]) async {
    final b = await readExact(4);
    return ByteData.sublistView(b).getUint32(0, endian);
  }

  Future<int> readInt32([Endian endian = Endian.big]) async {
    final b = await readExact(4);
    return ByteData.sublistView(b).getInt32(0, endian);
  }

  Future<int> readUint64([Endian endian = Endian.big]) async {
    final b = await readExact(8);
    return ByteData.sublistView(b).getUint64(0, endian);
  }

  void _flushWaiters([Object? error, StackTrace? st]) {
    while (_waiters.isNotEmpty) {
      final head = _waiters.first;
      if (_buffer.length >= head.needed) {
        _waiters.removeAt(0);
        final out = Uint8List.fromList(_buffer.sublist(0, head.needed));
        _buffer.removeRange(0, head.needed);
        head.completer.complete(out);
      } else if (error != null) {
        _waiters.removeAt(0);
        head.completer.completeError(error, st);
      } else if (_eof) {
        _waiters.removeAt(0);
        head.completer.completeError(
          StateError(
            'Unexpected EOF while waiting for ${head.needed} bytes (had ${_buffer.length})',
          ),
        );
      } else {
        break;
      }
    }
  }

  Future<void> dispose() => _subscription.cancel();
}

final class _ReadWaiter {
  _ReadWaiter(this.needed, this.completer);

  final int needed;
  final Completer<Uint8List> completer;
}
