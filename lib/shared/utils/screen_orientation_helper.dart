import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 全局屏幕方向与沉浸式系统栏工具。
///
/// 区分「业务页面期望态」与「应用锁竖屏覆盖态」：锁屏期间强制竖屏与非沉浸式，
/// 避免底层页面覆盖方向；解锁后按最新期望态自动复原（例如回到横屏播放器）。
class ScreenOrientationHelper {
  const ScreenOrientationHelper._();

  @visibleForTesting
  static Future<void> Function(List<DeviceOrientation>)? orientationsSetter;

  @visibleForTesting
  static Future<void> Function(SystemUiMode)? systemUiModeSetter;

  static bool _desiredLandscape = false;
  static bool _desiredImmersive = false;
  static bool _lockPortraitOverride = false;

  static bool get hasLandscapeContent => _desiredLandscape;
  static bool get isLockPortraitOverrideActive => _lockPortraitOverride;

  static Future<void> _setOrientations(List<DeviceOrientation> orientations) {
    final setter = orientationsSetter ?? SystemChrome.setPreferredOrientations;
    return setter(orientations);
  }

  static Future<void> _setUiMode(SystemUiMode mode) {
    final setter = systemUiModeSetter ?? SystemChrome.setEnabledSystemUIMode;
    return setter(mode);
  }

  static Future<void> _applyOrientation(bool landscape) {
    return _setOrientations(
      landscape
          ? const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]
          : const [DeviceOrientation.portraitUp],
    );
  }

  @visibleForTesting
  static void resetTestHooks() {
    orientationsSetter = null;
    systemUiModeSetter = null;
    _desiredLandscape = false;
    _desiredImmersive = false;
    _lockPortraitOverride = false;
  }

  /// 进入全屏沉浸式（隐藏状态栏与导航栏，边缘轻扫可短暂呼出）。
  static Future<void> enterImmersive() {
    _desiredImmersive = true;
    if (_lockPortraitOverride) return Future<void>.value();
    return _setUiMode(SystemUiMode.immersiveSticky);
  }

  /// 切换横屏或竖屏。
  static Future<void> setLandscape(bool landscape) {
    _desiredLandscape = landscape;
    if (_lockPortraitOverride) return Future<void>.value();
    return _applyOrientation(landscape);
  }

  /// 恢复竖屏锁定。
  static Future<void> restorePortrait() {
    _desiredLandscape = false;
    if (_lockPortraitOverride) return Future<void>.value();
    return _applyOrientation(false);
  }

  /// 退出沉浸式并恢复竖屏 + Edge-to-Edge 系统栏。
  static Future<void> exitImmersiveToPortrait() async {
    _desiredLandscape = false;
    _desiredImmersive = false;
    if (_lockPortraitOverride) return;
    await _applyOrientation(false);
    await _setUiMode(SystemUiMode.edgeToEdge);
  }

  /// 应用锁生效期间强制切为竖屏并退出沉浸式，保障屏下指纹可正常触发。
  static Future<void> enterLockPortraitOverride() async {
    _lockPortraitOverride = true;
    await _applyOrientation(false);
    await _setUiMode(SystemUiMode.edgeToEdge);
  }

  /// 解锁或关闭应用锁后撤销竖屏覆盖，按底层页面最新期望态恢复方向与系统栏。
  static Future<void> exitLockPortraitOverride() async {
    if (!_lockPortraitOverride) return;
    _lockPortraitOverride = false;
    await _applyOrientation(_desiredLandscape);
    await _setUiMode(
      _desiredImmersive ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }
}
