import 'package:flutter/services.dart';

/// 播放器设备能力：屏幕常亮、窗口亮度、媒体音量。
///
/// 原生实现见 `PlayerControlChannel.kt`；缺失实现（桌面 / 单测）时静默降级，
/// 不向上抛异常影响播放。
class PlayerDeviceControls {
  PlayerDeviceControls({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.litedl.app/player');

  final MethodChannel _channel;
  bool _keepScreenOn = false;

  Future<void> setKeepScreenOn(bool enabled) async {
    if (_keepScreenOn == enabled) return;
    _keepScreenOn = enabled;
    await _invoke('setKeepScreenOn', {'enabled': enabled});
  }

  /// 当前亮度 0..1（窗口覆盖优先，否则系统亮度）。
  Future<double> getBrightness() async =>
      await _invoke<double>('getBrightness') ?? 1.0;

  Future<void> setBrightness(double value) =>
      _invoke('setBrightness', {'value': value.clamp(0.01, 1.0).toDouble()});

  /// 退出播放器时恢复系统亮度接管。
  Future<void> clearBrightnessOverride() => _invoke('clearBrightnessOverride');

  /// 当前媒体音量 0..1。
  Future<double> getVolume() async => await _invoke<double>('getVolume') ?? 0.5;

  Future<void> setVolume(double fraction) =>
      _invoke('setVolume', {'fraction': fraction.clamp(0.0, 1.0).toDouble()});

  Future<T?> _invoke<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
