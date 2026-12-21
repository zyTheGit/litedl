import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

const MethodChannel _kEngineChannel = MethodChannel('com.litedl.app/engine');

/// 清空内置浏览器的 WebView 磁盘缓存。
///
/// 先触发 WebView 内存/Chromium 缓存驱逐，再等待原生磁盘缓存异步清理完成并
/// 扫除 `Code Cache` 等残余目录；Cookie、localStorage 与已下载视频均不受影响。
/// 需要连登录态一起清时，调用方须另行调用 [clearBrowserCookiesAndSiteData]
/// （退出清理与设置页「清除缓存与浏览记录」均为双调用）。
/// 失败时向上抛，让调用方提示真实结果，而不是"点了没反应却报成功"。
Future<void> clearBrowserCache() async {
  Object? webViewError;
  var clearedByPlugin = false;
  try {
    await InAppWebViewController.clearAllCache(includeDiskFiles: true);
    clearedByPlugin = true;
  } on MissingPluginException catch (e) {
    webViewError = e;
  }

  var clearedByNative = false;
  try {
    await _kEngineChannel.invokeMethod<num>('clearBrowserCache');
    clearedByNative = true;
  } on MissingPluginException catch (e) {
    webViewError ??= e;
  }

  if (!clearedByPlugin && !clearedByNative && webViewError != null) {
    throw webViewError;
  }
}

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
