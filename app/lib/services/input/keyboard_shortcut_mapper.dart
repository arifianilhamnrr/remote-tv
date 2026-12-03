import 'package:flutter/services.dart';

import '../../domain/models/remote_key.dart';

/// Translates desktop physical keyboard events into Android TV [RemoteKey] or
/// direct UTF-8 character input.
abstract final class KeyboardShortcutMapper {
  static RemoteKey? mapLogicalKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.arrowUp) return RemoteKey.dpadUp;
    if (key == LogicalKeyboardKey.arrowDown) return RemoteKey.dpadDown;
    if (key == LogicalKeyboardKey.arrowLeft) return RemoteKey.dpadLeft;
    if (key == LogicalKeyboardKey.arrowRight) return RemoteKey.dpadRight;
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      return RemoteKey.dpadCenter;
    }
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack) {
      return RemoteKey.back;
    }
    if (key == LogicalKeyboardKey.backspace) return RemoteKey.del;
    if (key == LogicalKeyboardKey.home) return RemoteKey.home;
    if (key == LogicalKeyboardKey.contextMenu || key == LogicalKeyboardKey.f1) {
      return RemoteKey.menu;
    }
    if (key == LogicalKeyboardKey.audioVolumeUp ||
        key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.numpadAdd) {
      return RemoteKey.volumeUp;
    }
    if (key == LogicalKeyboardKey.audioVolumeDown ||
        key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      return RemoteKey.volumeDown;
    }
    if (key == LogicalKeyboardKey.audioVolumeMute ||
        key == LogicalKeyboardKey.keyM) {
      return RemoteKey.volumeMute;
    }
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.space) {
      return RemoteKey.playPause;
    }
    if (key == LogicalKeyboardKey.mediaTrackNext) return RemoteKey.mediaNext;
    if (key == LogicalKeyboardKey.mediaTrackPrevious) return RemoteKey.mediaPrev;
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      return RemoteKey.num0;
    }
    if (key == LogicalKeyboardKey.digit1 || key == LogicalKeyboardKey.numpad1) {
      return RemoteKey.num1;
    }
    if (key == LogicalKeyboardKey.digit2 || key == LogicalKeyboardKey.numpad2) {
      return RemoteKey.num2;
    }
    if (key == LogicalKeyboardKey.digit3 || key == LogicalKeyboardKey.numpad3) {
      return RemoteKey.num3;
    }
    if (key == LogicalKeyboardKey.digit4 || key == LogicalKeyboardKey.numpad4) {
      return RemoteKey.num4;
    }
    if (key == LogicalKeyboardKey.digit5 || key == LogicalKeyboardKey.numpad5) {
      return RemoteKey.num5;
    }
    if (key == LogicalKeyboardKey.digit6 || key == LogicalKeyboardKey.numpad6) {
      return RemoteKey.num6;
    }
    if (key == LogicalKeyboardKey.digit7 || key == LogicalKeyboardKey.numpad7) {
      return RemoteKey.num7;
    }
    if (key == LogicalKeyboardKey.digit8 || key == LogicalKeyboardKey.numpad8) {
      return RemoteKey.num8;
    }
    if (key == LogicalKeyboardKey.digit9 || key == LogicalKeyboardKey.numpad9) {
      return RemoteKey.num9;
    }
    return null;
  }
}
