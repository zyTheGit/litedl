import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:litedl/core/models/proxy_config.dart';

typedef BrowserProxyApplier = Future<void> Function(ProxyConfig config);

/// 将应用内代理配置同步给 Android WebView（[ProxyController]）。
///
/// 在测试环境或不支持 `PROXY_OVERRIDE` 的旧版 WebView 上安全静默跳过。
Future<void> applyBrowserProxy(ProxyConfig config) async {
  try {
    if (InAppWebViewPlatform.instance == null) return;
    final supported =
        await WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE);
    if (!supported) return;

    final controller = ProxyController.instance();
    if (!config.isActive) {
      await controller.clearProxyOverride();
      return;
    }
    await controller.setProxyOverride(
      settings: ProxySettings(
        proxyRules: [ProxyRule(url: config.webViewProxyUrl)],
      ),
    );
  } catch (_) {
    // 平台通道不可用（如 Widget 单测）或系统 WebView 不支持时安全跳过。
  }
}
