import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// 清空内置浏览器的 WebView 磁盘缓存。
///
/// 只动 HTTP/资源缓存：Cookie 与登录态、localStorage、已下载视频都不受影响。
/// 失败时向上抛，让调用方提示真实结果，而不是"点了没反应却报成功"。
Future<void> clearBrowserCache() =>
    InAppWebViewController.clearAllCache(includeDiskFiles: true);

/// 清空内置浏览器站点 Cookie 与本地存储（localStorage / IndexedDB 等登录态）。
Future<void> clearBrowserCookiesAndSiteData() async {
  Object? lastError;
  var anySucceeded = false;
  try {
    await CookieManager.instance().deleteAllCookies();
    anySucceeded = true;
  } catch (e) {
    lastError = e;
  }
  try {
    await WebStorageManager.instance().deleteAllData();
    anySucceeded = true;
  } catch (e) {
    lastError ??= e;
  }
  if (!anySucceeded && lastError != null) {
    throw lastError;
  }
}
