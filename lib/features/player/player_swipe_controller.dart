import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:litedl/features/player/player_device_controls.dart';
import 'package:litedl/features/player/player_swipe_hud.dart';

@immutable
class PlayerSwipeState {
  const PlayerSwipeState({
    this.visible = false,
    this.kind = PlayerSwipeDimmerKind.brightness,
    this.value = 0,
  });

  final bool visible;
  final PlayerSwipeDimmerKind kind;
  final double value;
}

/// 左半屏纵向调亮度、右半屏纵向调音量的手势状态机（含 HUD 自动隐藏）。
class PlayerSwipeController {
  PlayerSwipeController({
    required this._device,
    required this.onChanged,
  });

  final PlayerDeviceControls _device;
  final VoidCallback onChanged;

  bool _wanted = false;
  PlayerSwipeDimmerKind _kind = PlayerSwipeDimmerKind.brightness;
  double _value = -1;
  double _pendingDy = 0;
  bool _visible = false;
  Timer? _hideTimer;

  PlayerSwipeState get state => PlayerSwipeState(
        visible: _visible,
        kind: _kind,
        value: _value.clamp(0.0, 1.0).toDouble(),
      );

  Future<void> begin(bool leftHalf, double screenHeight) async {
    final kind = leftHalf
        ? PlayerSwipeDimmerKind.brightness
        : PlayerSwipeDimmerKind.volume;
    _wanted = true;
    _kind = kind;
    _value = -1;
    _pendingDy = 0;
    _hideTimer?.cancel();
    final value = leftHalf
        ? await _device.getBrightness()
        : await _device.getVolume();
    if (!_wanted || _kind != kind) return;
    final pending = _pendingDy;
    _pendingDy = 0;
    final next = (value - pending / screenHeight).clamp(0.0, 1.0).toDouble();
    _value = next;
    _apply(next);
    _visible = true;
    onChanged();
  }

  void update(double dy, double screenHeight) {
    if (!_wanted) return;
    if (_value < 0) {
      _pendingDy += dy;
      return;
    }
    final next = (_value - dy / screenHeight).clamp(0.0, 1.0).toDouble();
    if (next == _value) return;
    _value = next;
    _apply(next);
    onChanged();
  }

  void end() {
    if (!_wanted) return;
    _wanted = false;
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 800), () {
      _visible = false;
      onChanged();
    });
  }

  void _apply(double value) {
    if (_kind == PlayerSwipeDimmerKind.brightness) {
      unawaited(_device.setBrightness(value));
    } else {
      unawaited(_device.setVolume(value));
    }
  }

  void dispose() {
    _hideTimer?.cancel();
  }
}
