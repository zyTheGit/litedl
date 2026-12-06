/// 嗅探浏览器共享常量：UA 形态与 WebView 内允许导航的协议白名单。
library;

/// 桌面版 UA。
const String kDesktopUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

/// 手机版 UA 必须显式下发：把 `userAgent` 设成 `null` 只是「本次不覆盖」，
/// 不会把已切换过的桌面 UA 改回移动 UA（WebView 会一直沿用上一次的值）。
/// 采用标准 WebView 形态（含 `; wv)` 与 `Version/4.0`），站点才会走 H5
/// 而不是试图唤起原生 App。
const String kMobileUserAgent =
    'Mozilla/5.0 (Linux; Android 13; Pixel 7 Build/TQ3A.230901.001; wv) '
    'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 '
    'Chrome/120.0.6099.144 Mobile Safari/537.36';

/// 嗅探浏览器的「无页面」状态地址。
const String kBrowserBlankUrl = 'about:blank';

/// 地址栏文案：空文档显示为空串（由 hint 提示），已加载页面显示完整 URL。
String browserUrlBarText(String url) => url == kBrowserBlankUrl ? '' : url;

/// 判断当前空白文档回调是否属于启动或跳转过程中的瞬态 `about:blank`，应忽略以免清空地址栏或误停进度条。
bool shouldIgnoreBlankNavigation({
  required String? url,
  required String? pendingUrl,
  required String currentUrl,
  required bool loading,
}) {
  final text = url?.trim() ?? '';
  final isBlank = text.isEmpty || text == kBrowserBlankUrl;
  if (!isBlank) return false;
  return pendingUrl != null || (loading && currentUrl != kBrowserBlankUrl);
}

/// 允许在 WebView 内直接导航的协议；`baiduboxapp://`、`intent://` 等
/// 唤起原生 App 的协议会被拦截，否则会落到 ERR_UNKNOWN_URL_SCHEME 错误页。
const Set<String> kInAppSchemes = <String>{
  'http',
  'https',
  'about',
  'data',
  'file',
  'blob',
};
