import 'dart:math';

/// Video codecs supported by scrcpy-server.
enum ScrcpyVideoCodec {
  h264('h264', 0x68323634),
  h265('h265', 0x68323635),
  av1('av1', 0x00617631);

  const ScrcpyVideoCodec(this.cliName, this.codecId);

  final String cliName;
  final int codecId;

  static ScrcpyVideoCodec? fromId(int id) {
    for (final codec in values) {
      if (codec.codecId == id) return codec;
    }
    return null;
  }
}

/// Quality preset for screen mirroring.
enum ScrcpyQualityPreset {
  saver(maxSize: 960, videoBitRate: 4000000, maxFps: 30),
  balanced(maxSize: 1280, videoBitRate: 8000000, maxFps: 60),
  sharp(maxSize: 1920, videoBitRate: 14000000, maxFps: 60);

  const ScrcpyQualityPreset({
    required this.maxSize,
    required this.videoBitRate,
    required this.maxFps,
  });

  final int maxSize;
  final int videoBitRate;
  final int maxFps;
}

/// Configuration used to start `com.genymobile.scrcpy.Server` over ADB.
final class ScrcpyOptions {
  ScrcpyOptions({
    this.serverVersion = defaultServerVersion,
    int? scid,
    this.videoCodec = ScrcpyVideoCodec.h264,
    this.maxSize = 1280,
    this.videoBitRate = 8000000,
    this.maxFps = 60,
    this.audio = false,
    this.control = true,
    this.stayAwake = false,
    this.powerOffOnClose = false,
    this.clipboardAutosync = true,
    this.sendFrameMeta = true,
    this.sendDeviceMeta = true,
    this.sendDummyByte = true,
    this.remoteServerPath = '/data/local/tmp/scrcpy-server.jar',
  }) : scid = scid ?? Random.secure().nextInt(0x7FFFFFFF);

  static const String defaultServerVersion = '5.0.1';

  final String serverVersion;
  final int scid;
  final ScrcpyVideoCodec videoCodec;
  final int maxSize;
  final int videoBitRate;
  final int maxFps;
  final bool audio;
  final bool control;
  final bool stayAwake;
  final bool powerOffOnClose;
  final bool clipboardAutosync;
  final bool sendFrameMeta;
  final bool sendDeviceMeta;
  final bool sendDummyByte;
  final String remoteServerPath;

  String get scidHex => scid.toRadixString(16).padLeft(8, '0');

  /// Abstract UNIX socket name used by ADB `localabstract:<name>`.
  String get socketName => 'scrcpy_$scidHex';

  /// Builds the exact shell command to invoke `scrcpy-server`.
  String buildServerCommand() {
    final args = <String>[
      'CLASSPATH=$remoteServerPath',
      'app_process',
      '/',
      'com.genymobile.scrcpy.Server',
      serverVersion,
      'scid=$scidHex',
      'tunnel_forward=true',
      'video_codec=${videoCodec.cliName}',
      if (maxSize > 0) 'max_size=$maxSize',
      'video_bit_rate=$videoBitRate',
      if (maxFps > 0) 'max_fps=$maxFps',
      'audio=$audio',
      'control=$control',
      'stay_awake=$stayAwake',
      'power_off_on_close=$powerOffOnClose',
      'clipboard_autosync=$clipboardAutosync',
      'send_frame_meta=$sendFrameMeta',
      'send_device_meta=$sendDeviceMeta',
      'send_dummy_byte=$sendDummyByte',
    ];
    return args.join(' ');
  }
}
