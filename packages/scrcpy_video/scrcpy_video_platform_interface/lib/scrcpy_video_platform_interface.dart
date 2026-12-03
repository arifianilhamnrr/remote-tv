import 'package:flutter/services.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// Video codec supported by [ScrcpyVideoPlatform].
enum ScrcpyDecoderCodec {
  h264('h264'),
  h265('h265'),
  av1('av1');

  const ScrcpyDecoderCodec(this.wireName);
  final String wireName;
}

/// Native decoder health & frame counters reported via `getStats`.
final class VideoDecoderStats {
  const VideoDecoderStats({
    this.inputPackets = 0,
    this.configPackets = 0,
    this.decodedFrames = 0,
    this.presentedFrames = 0,
    this.sendErrors = 0,
    this.decodedWidth = 0,
    this.decodedHeight = 0,
    this.nonBlack = false,
    this.codecReady = true,
    this.lastError = '',
  });

  final int inputPackets;
  final int configPackets;
  final int decodedFrames;
  final int presentedFrames;
  final int sendErrors;
  final int decodedWidth;
  final int decodedHeight;
  final bool nonBlack;
  final bool codecReady;
  final String lastError;
}

/// Platform interface for native hardware/FFmpeg scrcpy video decoders.
abstract class ScrcpyVideoPlatform extends PlatformInterface {
  ScrcpyVideoPlatform() : super(token: _token);

  static final Object _token = Object();
  static ScrcpyVideoPlatform _instance = MethodChannelScrcpyVideo();

  static ScrcpyVideoPlatform get instance => _instance;

  static set instance(ScrcpyVideoPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  /// Creates a native decoder + Flutter texture and returns its `textureId`.
  Future<int> create({
    required int width,
    required int height,
    required ScrcpyDecoderCodec codec,
  }) {
    throw UnimplementedError('create() has not been implemented.');
  }

  /// Submits an encoded Annex-B frame/config packet to the decoder for [textureId].
  Future<void> decode({
    required int textureId,
    required Uint8List data,
    required int ptsUs,
    required bool isConfig,
    required bool isKeyFrame,
  }) {
    throw UnimplementedError('decode() has not been implemented.');
  }

  /// Notifies the decoder of a stream resolution change.
  Future<void> resize({
    required int textureId,
    required int width,
    required int height,
  }) {
    throw UnimplementedError('resize() has not been implemented.');
  }

  /// Releases the decoder and Flutter texture for [textureId].
  Future<void> dispose({required int textureId}) {
    throw UnimplementedError('dispose() has not been implemented.');
  }

  /// Queries optional native decoder diagnostics for [textureId].
  Future<VideoDecoderStats?> getStats({required int textureId}) async => null;
}

/// Default method-channel implementation communicating with native OS plugins.
class MethodChannelScrcpyVideo extends ScrcpyVideoPlatform {
  final MethodChannel _channel = const MethodChannel('dev.remotetv/scrcpy_video');

  @override
  Future<int> create({
    required int width,
    required int height,
    required ScrcpyDecoderCodec codec,
  }) async {
    final id = await _channel.invokeMethod<int>('create', <String, Object>{
      'width': width,
      'height': height,
      'codec': codec.wireName,
    });
    if (id == null) {
      throw PlatformException(
        code: 'NULL_TEXTURE',
        message: 'Native scrcpy_video plugin returned null textureId',
      );
    }
    return id;
  }

  @override
  Future<void> decode({
    required int textureId,
    required Uint8List data,
    required int ptsUs,
    required bool isConfig,
    required bool isKeyFrame,
  }) {
    return _channel.invokeMethod<void>('decode', <String, Object>{
      'textureId': textureId,
      'data': data,
      'ptsUs': ptsUs,
      'isConfig': isConfig,
      'isKeyFrame': isKeyFrame,
    });
  }

  @override
  Future<void> resize({
    required int textureId,
    required int width,
    required int height,
  }) {
    return _channel.invokeMethod<void>('resize', <String, Object>{
      'textureId': textureId,
      'width': width,
      'height': height,
    });
  }

  @override
  Future<void> dispose({required int textureId}) {
    return _channel.invokeMethod<void>('dispose', <String, Object>{
      'textureId': textureId,
    });
  }

  @override
  Future<VideoDecoderStats?> getStats({required int textureId}) async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getStats',
        <String, Object>{'textureId': textureId},
      );
      if (raw == null) return null;
      return VideoDecoderStats(
        inputPackets: (raw['inputPackets'] as num?)?.toInt() ?? 0,
        configPackets: (raw['configPackets'] as num?)?.toInt() ?? 0,
        decodedFrames: (raw['decodedFrames'] as num?)?.toInt() ?? 0,
        presentedFrames: (raw['presentedFrames'] as num?)?.toInt() ?? 0,
        sendErrors: (raw['sendErrors'] as num?)?.toInt() ?? 0,
        decodedWidth: (raw['decodedWidth'] as num?)?.toInt() ?? 0,
        decodedHeight: (raw['decodedHeight'] as num?)?.toInt() ?? 0,
        nonBlack: (raw['nonBlack'] as bool?) ?? false,
        codecReady: (raw['codecReady'] as bool?) ?? true,
        lastError: (raw['lastError'] as String?) ?? '',
      );
    } on MissingPluginException {
      return null;
    }
  }
}
