import 'package:flutter/foundation.dart';

/// Capabilities supported by an active controller transport.
enum TvCapability {
  keys,
  volume,
  power,
  text,
  appLaunch,
  mirror,
  touch,
  shell,
  installApk,
  screenshot,
}

/// Lifecycle state for an individual transport path (`ATV`, `ADB`, `Mirror`).
enum TransportStatus {
  disconnected,
  connecting,
  awaitingUser,
  connected,
  error,
}

@immutable
final class PathHealth {
  const PathHealth({
    this.status = TransportStatus.disconnected,
    this.message,
  });

  final TransportStatus status;
  final String? message;

  bool get isConnected => status == TransportStatus.connected;
  bool get isBusy =>
      status == TransportStatus.connecting ||
      status == TransportStatus.awaitingUser;
}

/// Live metrics for an active scrcpy mirror stream.
@immutable
final class MirrorStats {
  const MirrorStats({
    this.width = 0,
    this.height = 0,
    this.fps = 0,
    this.bitrateMbps = 0,
    this.latencyMs = 0,
    this.stage = '',
    this.displayPowerOn = true,
    this.decodedFrames = 0,
    this.presentedFrames = 0,
    this.sendErrors = 0,
    this.nonBlack,
    this.decoderError,
  });

  final int width;
  final int height;
  final int fps;
  final double bitrateMbps;
  final int latencyMs;
  final String stage;
  final bool displayPowerOn;
  final int decodedFrames;
  final int presentedFrames;
  final int sendErrors;
  final bool? nonBlack;
  final String? decoderError;

  MirrorStats copyWith({
    int? width,
    int? height,
    int? fps,
    double? bitrateMbps,
    int? latencyMs,
    String? stage,
    bool? displayPowerOn,
    int? decodedFrames,
    int? presentedFrames,
    int? sendErrors,
    bool? nonBlack,
    String? decoderError,
  }) {
    return MirrorStats(
      width: width ?? this.width,
      height: height ?? this.height,
      fps: fps ?? this.fps,
      bitrateMbps: bitrateMbps ?? this.bitrateMbps,
      latencyMs: latencyMs ?? this.latencyMs,
      stage: stage ?? this.stage,
      displayPowerOn: displayPowerOn ?? this.displayPowerOn,
      decodedFrames: decodedFrames ?? this.decodedFrames,
      presentedFrames: presentedFrames ?? this.presentedFrames,
      sendErrors: sendErrors ?? this.sendErrors,
      nonBlack: nonBlack ?? this.nonBlack,
      decoderError: decoderError ?? this.decoderError,
    );
  }
}
