import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:litedl/features/browser/browser_back_policy.dart';
import 'package:litedl/features/player/player_device_controls.dart';
import 'package:litedl/shared/utils/screen_orientation_helper.dart';

/// 嗅探浏览器内网页视频全屏控制器。
///
/// 协调系统沉浸栏、横竖屏方向与屏幕常亮，并统一封装网页全屏/返回键决策。
class BrowserFullscreenController extends ChangeNotifier {
  BrowserFullscreenController({PlayerDeviceControls? device})
      : _device = device ?? PlayerDeviceControls();

  static const String detectVideoOrientationJs =
      "(function(){try{var fs=document.fullscreenElement||document.webkitFullscreenElement;var v=(fs&&fs.tagName==='VIDEO')?fs:(fs&&fs.querySelector?fs.querySelector('video'):null);if(!v){var vs=document.querySelectorAll('video');for(var i=0;i<vs.length;i++){if(!vs[i].paused){v=vs[i];break;}}}if(v&&v.videoWidth>0&&v.videoHeight>0){return v.videoHeight>v.videoWidth?'portrait':'landscape';}}catch(e){}return 'landscape';})();";

  static const String exitFullscreenJs =
      '(function(){try{if(document.exitFullscreen){document.exitFullscreen();}else if(document.webkitExitFullscreen){document.webkitExitFullscreen();}}catch(e){}})();';

  final PlayerDeviceControls _device;
  bool _isFullscreen = false;
  int _epoch = 0;

  bool get isFullscreen => _isFullscreen;

  Future<void> enter(InAppWebViewController? web) async {
    final token = ++_epoch;
    if (!_isFullscreen) {
      _isFullscreen = true;
      notifyListeners();
    }
    await _device.setKeepScreenOn(true);
    await ScreenOrientationHelper.enterImmersive();

    var isPortraitVideo = false;
    if (web != null) {
      try {
        final raw = await web.evaluateJavascript(
          source: detectVideoOrientationJs,
        );
        if (raw is String && raw.trim().toLowerCase() == 'portrait') {
          isPortraitVideo = true;
        }
      } catch (_) {
        // 跨源 iframe 或脚本不可达时默认视为横屏正片。
      }
    }
    if (!_isFullscreen || token != _epoch) return;
    await ScreenOrientationHelper.setLandscape(!isPortraitVideo);
  }

  Future<void> exit() async {
    if (!_isFullscreen) return;
    _isFullscreen = false;
    _epoch++;
    notifyListeners();
    await ScreenOrientationHelper.exitImmersiveToPortrait();
    await _device.setKeepScreenOn(false);
  }

  Future<void> exitViaBack(InAppWebViewController? web) async {
    if (web != null) {
      try {
        await web.evaluateJavascript(source: exitFullscreenJs);
      } catch (_) {}
    }
    await exit();
  }

  void syncBackHandle(BrowserBackHandle? handle, {required bool canGoBack}) {
    handle?.canConsumeBack.value = _isFullscreen || canGoBack;
  }

  Future<bool> handleBack(
    InAppWebViewController? web, {
    required bool isActive,
    required Future<void> Function() goBack,
  }) async {
    final hasHistory = web != null && await web.canGoBack();
    switch (resolveBrowserBackIntent(
      tabActive: isActive,
      canGoBack: hasHistory,
      inFullscreen: _isFullscreen,
    )) {
      case BrowserBackIntent.exitFullscreen:
        await exitViaBack(web);
        return true;
      case BrowserBackIntent.webViewBack:
        await goBack();
        return true;
      case BrowserBackIntent.exitApp:
        return false;
    }
  }

  @override
  void dispose() {
    if (_isFullscreen) unawaited(exit());
    super.dispose();
  }
}
