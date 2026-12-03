import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:scrcpy_video_platform_interface/scrcpy_video_platform_interface.dart';

export 'package:scrcpy_video_platform_interface/scrcpy_video_platform_interface.dart'
    show ScrcpyDecoderCodec, VideoDecoderStats;

/// Controls a native hardware/FFmpeg video decoder backed by a Flutter [Texture].
final class VideoDecoderController extends ChangeNotifier {
  int? _textureId;
  int _width = 0;
  int _height = 0;
  int _framesDecoded = 0;
  bool _disposed = false;
  Future<void> _decodeQueue = Future<void>.value();

  int? get textureId => _textureId;
  int get width => _width;
  int get height => _height;
  int get framesDecoded => _framesDecoded;
  bool get isReady => _textureId != null && _width > 0 && _height > 0;

  /// Creates the native decoder and Flutter texture. Returns the texture ID.
  Future<int> create({
    required int width,
    required int height,
    ScrcpyDecoderCodec codec = ScrcpyDecoderCodec.h264,
  }) async {
    if (_disposed) throw StateError('VideoDecoderController is disposed');
    if (_textureId != null) {
      await ScrcpyVideoPlatform.instance.dispose(textureId: _textureId!);
      _textureId = null;
    }
    final id = await ScrcpyVideoPlatform.instance.create(
      width: width,
      height: height,
      codec: codec,
    );
    _textureId = id;
    _width = width;
    _height = height;
    _framesDecoded = 0;
    notifyListeners();
    return id;
  }

  /// Enqueues an encoded frame or codec config packet to the native decoder
  /// while preserving strict packet order.
  void decode(
    Uint8List data, {
    required int ptsUs,
    required bool config,
    required bool keyFrame,
  }) {
    final id = _textureId;
    if (_disposed || id == null || data.isEmpty) return;
    _decodeQueue = _decodeQueue.then((_) async {
      if (_disposed || _textureId != id) return;
      await ScrcpyVideoPlatform.instance.decode(
        textureId: id,
        data: data,
        ptsUs: ptsUs,
        isConfig: config,
        isKeyFrame: keyFrame,
      );
      if (!config) {
        _framesDecoded++;
      }
    }).catchError((Object _) {});
  }

  /// Notifies the decoder of a stream resolution change (e.g. rotation).
  Future<void> resize(int width, int height) async {
    final id = _textureId;
    if (_disposed || id == null) return;
    await _decodeQueue;
    await ScrcpyVideoPlatform.instance.resize(
      textureId: id,
      width: width,
      height: height,
    );
    _width = width;
    _height = height;
    notifyListeners();
  }

  /// Returns native decoder diagnostics when supported by the platform plugin.
  Future<VideoDecoderStats?> getStats() async {
    final id = _textureId;
    if (_disposed || id == null) return null;
    return ScrcpyVideoPlatform.instance.getStats(textureId: id);
  }

  /// Releases the current native decoder and texture while keeping the
  /// controller reusable for future sessions.
  Future<void> reset() async {
    final id = _textureId;
    _textureId = null;
    _width = 0;
    _height = 0;
    _framesDecoded = 0;
    if (!_disposed) {
      notifyListeners();
    }
    await _decodeQueue;
    if (id != null) {
      try {
        await ScrcpyVideoPlatform.instance.dispose(textureId: id);
      } catch (_) {
        // Ignore cleanup errors during teardown.
      }
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await reset();
    super.dispose();
  }
}

/// Renders a [VideoDecoderController] inside its native aspect ratio.
class ScrcpyVideoView extends StatelessWidget {
  const ScrcpyVideoView({
    super.key,
    required this.controller,
    this.filterQuality = FilterQuality.low,
  });

  final VideoDecoderController controller;
  final FilterQuality filterQuality;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final id = controller.textureId;
        if (id == null || controller.width <= 0 || controller.height <= 0) {
          return const SizedBox.shrink();
        }
        return AspectRatio(
          aspectRatio: controller.width / controller.height,
          child: Texture(
            textureId: id,
            filterQuality: filterQuality,
          ),
        );
      },
    );
  }
}
