import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Tracks backdrop brightness with EMA smoothing (`alpha = 0.35`) and hysteresis
/// (`0.60 / 0.45`) so foreground ink and adaptive tint flip cleanly without jitter.
///
/// Mirrors `BackdropLuminanceMeter` from `QWEA0/Liquid-Glass-Android`.
final class BackdropLuminanceEstimator extends ChangeNotifier {
  BackdropLuminanceEstimator({
    Duration normalInterval = const Duration(milliseconds: 350),
    Duration batterySaverInterval = const Duration(milliseconds: 1000),
  })  : _normalInterval = normalInterval,
        _batterySaverInterval = batterySaverInterval;

  static const double emaAlpha = 0.35;
  static const double overLightOnThreshold = 0.60;
  static const double overLightOffThreshold = 0.45;

  final Duration _normalInterval;
  final Duration _batterySaverInterval;

  double _smoothedLuminance = 0.15;
  bool _isOverLight = false;
  bool _batterySaver = false;
  DateTime _lastSampleAt = DateTime.fromMillisecondsSinceEpoch(0);

  double get smoothedLuminance => _smoothedLuminance;
  bool get isOverLight => _isOverLight;

  void setBatterySaver(bool enabled) {
    _batterySaver = enabled;
  }

  /// Submits a measured backdrop luminance in `[0.0, 1.0]`.
  void submit(double luminance) {
    final clamped = luminance.clamp(0.0, 1.0);
    _smoothedLuminance += (clamped - _smoothedLuminance) * emaAlpha;

    final previous = _isOverLight;
    if (!_isOverLight && _smoothedLuminance > overLightOnThreshold) {
      _isOverLight = true;
    } else if (_isOverLight && _smoothedLuminance < overLightOffThreshold) {
      _isOverLight = false;
    }

    if (previous != _isOverLight) {
      notifyListeners();
    }
  }

  /// Sparsely samples an 8x8 grid from a 24x24 (or arbitrary) `ui.Image`.
  Future<void> sampleImageIfDue(ui.Image image) async {
    final now = DateTime.now();
    final minGap = _batterySaver ? _batterySaverInterval : _normalInterval;
    if (now.difference(_lastSampleAt) < minGap) return;
    _lastSampleAt = now;

    final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (byteData == null) return;

    final w = image.width;
    final h = image.height;
    if (w <= 0 || h <= 0) return;

    const grid = 8;
    final stepX = (w / grid).floor().clamp(1, w);
    final stepY = (h / grid).floor().clamp(1, h);

    var sum = 0.0;
    var count = 0;
    for (var y = stepY ~/ 2; y < h; y += stepY) {
      for (var x = stepX ~/ 2; x < w; x += stepX) {
        final offset = (y * w + x) * 4;
        if (offset + 2 < byteData.lengthInBytes) {
          final r = byteData.getUint8(offset);
          final g = byteData.getUint8(offset + 1);
          final b = byteData.getUint8(offset + 2);
          sum += (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
          count++;
        }
      }
    }
    if (count > 0) {
      submit(sum / count);
    }
  }
}
