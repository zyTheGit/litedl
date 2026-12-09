import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// 嗅探浏览器 WebView 的初始设置（与主题无关的部分集中在此）。
///
/// 三个刻意的取舍：
/// - 滚动条整体隐藏并改为浮层。根因是 `about:blank` 没有 viewport meta，WebView 会先按
///   980px 宽布局再缩放适配（实测 `visualViewport.scale ≈ 0.400`），页面天然横向溢出约
///   2.5 倍；双击一旦触发缩放，横向与纵向可滚范围同时成立，系统就把两条滚动条画出来。
///   隐藏滚动条是直接消除这层视觉噪音的做法；`INSIDE_INSET` 还会额外撑大 padding 挤压页面。
/// - `overScrollMode: never`：去掉滚动到尽头时的边缘拉伸/光晕。
/// - 开启 `supportZoom` 与 `builtInZoomControls` 并隐藏 `displayZoomControls`，在桌面版
///   等宽视口下支持双指捏合放大缩小，同时避免屏幕上出现旧式 +/- 浮动缩放按钮。
InAppWebViewSettings buildBrowserSettings({
  required bool isDark,
  bool desktopMode = false,
}) {
  final settings = InAppWebViewSettings(
    javaScriptEnabled: true,
    javaScriptCanOpenWindowsAutomatically: false,
    supportMultipleWindows: true,
    domStorageEnabled: true,
    mediaPlaybackRequiresUserGesture: false,
    allowsInlineMediaPlayback: true,
    useShouldOverrideUrlLoading: true,
    useShouldInterceptRequest: true,
    allowFileAccess: false,
    allowContentAccess: false,
    allowFileAccessFromFileURLs: false,
    allowUniversalAccessFromFileURLs: false,
    geolocationEnabled: false,
    safeBrowsingEnabled: true,
    supportZoom: true,
    builtInZoomControls: true,
    displayZoomControls: false,
    useWideViewPort: true,
    verticalScrollBarEnabled: false,
    horizontalScrollBarEnabled: false,
    scrollBarStyle: ScrollBarStyle.SCROLLBARS_OUTSIDE_OVERLAY,
    overScrollMode: OverScrollMode.NEVER,
    // 关闭 Hybrid Composition：使用 Texture Layer 合成 WebView，避免打开底部抽屉或预览弹窗时
    // 触发 FlutterImageView 叠层与 Android 视图同步，消除滑入/淡出动画掉帧。
    useHybridComposition: false,
  );
  applyBrowserViewportMode(settings, desktop: desktopMode);
  applyBrowserDarkSettings(settings, isDark);
  return settings;
}

/// 同步桌面版/手机版视口与双指缩放能力。
///
/// Android `WebSettings` 需要 `builtInZoomControls: true` 才会响应双指捏合缩放手势；
/// 桌面模式同时开启 `loadWithOverviewMode` 与 `DESKTOP` 视口偏好，方便整页缩放预览。
void applyBrowserViewportMode(
  InAppWebViewSettings settings, {
  required bool desktop,
}) {
  settings.supportZoom = true;
  settings.builtInZoomControls = true;
  settings.displayZoomControls = false;
  settings.useWideViewPort = true;
  settings.loadWithOverviewMode = desktop;
  settings.preferredContentMode = desktop
      ? UserPreferredContentMode.DESKTOP
      : UserPreferredContentMode.MOBILE;
}

/// 网页跟随 App 亮/暗主题：开启算法暗化 + 同步 WebView 底色（避免加载白闪）。
///
/// 暗色能力分两层：新内核走 `algorithmicDarkeningAllowed`（尊重网页自带深色样式），
/// 旧内核回退 `forceDark`，两者同时下发以覆盖 Android 10–15 的差异。
/// 底色交给 Flutter 侧绘制（`transparentBackground`），避免加载瞬间白闪。
void applyBrowserDarkSettings(InAppWebViewSettings settings, bool isDark) {
  settings.algorithmicDarkeningAllowed = isDark;
  settings.forceDark = isDark ? ForceDark.AUTO : ForceDark.OFF;
  settings.forceDarkStrategy =
      ForceDarkStrategy.PREFER_WEB_THEME_OVER_USER_AGENT_DARKENING;
  settings.transparentBackground = true;
}
