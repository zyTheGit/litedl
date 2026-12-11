import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// 嗅探请求头补全器：把 WebView 当前站点的 Referer / Cookie / User-Agent
/// 统一补进候选下载请求的 headers，避免防盗链站点 403。
///
/// 单独成类便于纯 Dart 单测（CookieManager 通过构造函数注入），同时不增加
/// 已超限的 `browser_page.dart` 行数。
class SniffHeaderAugmenter {
  SniffHeaderAugmenter({CookieManager? cookieManager})
    : _injected = cookieManager;

  final CookieManager? _injected;
  CookieManager? _resolved;

  /// 懒解析：测试环境无平台通道时不提前实例化，避免污染页面构建。
  CookieManager get _cookieManager =>
      _injected ?? (_resolved ??= CookieManager.instance());

  /// 当前页面 URL 的 Cookie 串（`name=value; ...`），读取失败返回空串。
  Future<String> cookieHeader(String pageUrl) async {
    if (pageUrl.isEmpty) return '';
    final parsed = Uri.tryParse(pageUrl);
    if (parsed == null) return '';
    final uri = WebUri.uri(parsed);
    try {
      final cookies = await _cookieManager.getCookies(url: uri);
      if (cookies.isEmpty) return '';
      return cookies.map((c) => '${c.name}=${c.value}').join('; ');
    } catch (_) {
      return '';
    }
  }

  /// 合并出一套完整的防盗链请求头。
  ///
  /// [existing] 是请求/JS Hook 已携带的头；[pageUrl] 为当前页面地址，用于
  /// 兜底 Referer 与取 Cookie；[userAgent] 为 WebView 当前 UA。
  Future<Map<String, String>> augment({
    required String pageUrl,
    required String userAgent,
    Map<String, String> existing = const {},
  }) async {
    final cookie = pageUrl.isEmpty ? '' : await cookieHeader(pageUrl);
    return mergeMissingHeaders(
      existing: existing,
      pageUrl: pageUrl,
      userAgent: userAgent,
      cookie: cookie,
    );
  }

  static Map<String, String> mergeMissingHeaders({
    required Map<String, String> existing,
    required String pageUrl,
    required String userAgent,
    String cookie = '',
  }) {
    final result = <String, String>{...existing};
    bool hasHeader(String name) =>
        result.keys.any((key) => key.toLowerCase() == name.toLowerCase());
    if (userAgent.isNotEmpty && !hasHeader('User-Agent')) {
      result['User-Agent'] = userAgent;
    }
    if (pageUrl.isNotEmpty) {
      if (!hasHeader('Referer')) result['Referer'] = pageUrl;
      if (cookie.isNotEmpty && !hasHeader('Cookie')) result['Cookie'] = cookie;
    }
    return result;
  }
}
