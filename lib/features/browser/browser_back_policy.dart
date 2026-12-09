import 'package:flutter/foundation.dart';

/// 系统返回键（含 Android 左缘返回手势）在嗅探页的落点决策。
///
/// 背景：嗅探页挂在根路由的 `IndexedStack` 里，默认返回会 pop 根路由直接退出
/// Activity，WebView 随之销毁、地址栏回到 `about:blank`。这里把「是否全屏」、
/// 「是否还有上一页」与「嗅探 Tab 是否在前台」收在一个纯函数里，便于单测覆盖。
enum BrowserBackIntent {
  /// 先退出网页视频全屏并恢复竖屏。
  exitFullscreen,

  /// 交给 WebView 回退到上一页。
  webViewBack,

  /// 交给系统退出应用（无可回退历史）。
  exitApp,
}

BrowserBackIntent resolveBrowserBackIntent({
  required bool tabActive,
  required bool canGoBack,
  bool inFullscreen = false,
}) {
  if (tabActive && inFullscreen) return BrowserBackIntent.exitFullscreen;
  if (tabActive && canGoBack) return BrowserBackIntent.webViewBack;
  return BrowserBackIntent.exitApp;
}

/// 供根壳 `PopScope` 协调嗅探页网页回退/全屏退出的轻量句柄。
class BrowserBackHandle {
  final ValueNotifier<bool> canConsumeBack = ValueNotifier<bool>(false);
  Future<bool> Function()? handleBack;

  Future<bool> tryHandleBack() async {
    final handler = handleBack;
    if (handler == null) return false;
    return handler();
  }

  void dispose() {
    handleBack = null;
    canConsumeBack.dispose();
  }
}
