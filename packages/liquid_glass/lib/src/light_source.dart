import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Global directional light source for Liquid Glass specular rim lobes.
///
/// Default points from top-left at ~30 degrees from horizontal, matching the
/// iOS 26 Control Center highlight axes measured in the reference repository.
final class LightSourceController extends ChangeNotifier {
  LightSourceController({Offset? initialDirection})
      : _direction = _normalize(initialDirection ?? defaultDirection);

  /// Light rays travel toward bottom-right `(cos 30°, sin 30°) ≈ (0.866, 0.5)`
  /// so `-lightDir` faces top-left.
  static const Offset defaultDirection = Offset(0.866, 0.5);

  Offset _direction;
  Offset get direction => _direction;

  /// Updates light direction if change exceeds quantized threshold (`0.005`).
  void updateFromGravity(double gx, double gy) {
    final len = math.sqrt(gx * gx + gy * gy);
    final next = len < 0.15 ? defaultDirection : Offset(gx / len, gy / len);
    final qx = (next.dx * 200).round() / 200.0;
    final qy = (next.dy * 200).round() / 200.0;
    if ((qx - _direction.dx).abs() >= 0.005 ||
        (qy - _direction.dy).abs() >= 0.005) {
      _direction = _normalize(Offset(qx, qy));
      notifyListeners();
    }
  }

  void resetToDefault() {
    if (_direction != defaultDirection) {
      _direction = defaultDirection;
      notifyListeners();
    }
  }

  static Offset _normalize(Offset v) {
    final l = v.distance;
    return l > 0.0001 ? Offset(v.dx / l, v.dy / l) : defaultDirection;
  }
}
