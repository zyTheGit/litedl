import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:litedl/features/browser/sniff_capture_bridge.dart';
import 'package:litedl/features/browser/sniff_header_augmenter.dart';
import 'package:litedl/features/browser/sniff_js_hook.dart';
import 'package:litedl/features/browser/sniff_media_rules.dart';
import 'package:litedl/features/browser/webrtc_guard_script.dart';

/// 把 WebView 的三路回调适配成 [SniffCaptureBridge] 调用。
///
/// 单独成类的目的：`BrowserPage` 已接近 400 行上限（棘轮规则只减不增），
/// 而这层适配只关心类型转换、与页面状态无关，抽出来之后页面只需一行接线。
class BrowserCaptureHandlers {
  BrowserCaptureHandlers({
    required this.bridge,
    required this.currentUrl,
    required this.currentTitle,
    required this.headers,
    required this.userAgent,
  });

  final SniffCaptureBridge bridge;

  /// 请求头补全器（Referer / Cookie / UA）。
  final SniffHeaderAugmenter headers;

  /// 当前 WebView UA（手机版/桌面版跟随顶栏切换）。
  final String Function() userAgent;

  /// 回调取当前地址作为 `pageTitle`（嗅探项的来源页），保持惰性求值。
  final String Function() currentUrl;

  /// 当前页面真实标题（加载完成前为空），用于列表展示与关键字搜索。
  final String Function() currentTitle;

  /// JS Hook 上报的参数是 `List<dynamic>`，格式见 [SniffJsHook.handlerName]。
  /// `type == 'video'` 表示来源是 `<video>/<source>` 的 `src`（可信元素上下文）。
  void onJsMessage(List<dynamic> arguments) {
    if (arguments.isEmpty || arguments.first is! Map) return;
    final map = (arguments.first as Map).cast<String, dynamic>();
    final kind = map['type']?.toString() ?? '';
    bridge.recordJs(
      url: map['url']?.toString() ?? '',
      pageTitle: currentUrl(),
      pageName: currentTitle(),
      mimeType: map['mime']?.toString(),
      fromMediaElement: kind == 'video',
      headers: _stringHeaders(map['headers']),
    );
  }

  /// 原生层 `shouldInterceptRequest` 旁路：透传请求自带的完整头。
  void onNativeRequest(WebResourceRequest request) {
    bridge.recordNative(
      url: request.url.toString(),
      pageTitle: currentUrl(),
      pageName: currentTitle(),
      mimeType: request.headers?['Content-Type'],
      referer: request.headers?['Referer'],
      headers: _stringHeaders(request.headers),
    );
  }

  /// 原生层拦截：使用已补全的请求头（页面 Referer / Cookie / UA）。
  void onNativeRequestWithHeaders(
    WebResourceRequest request,
    Map<String, String> headers,
  ) {
    bridge.recordNative(
      url: request.url.toString(),
      pageTitle: currentUrl(),
      pageName: currentTitle(),
      mimeType: request.headers?['Content-Type'] ?? headers['Content-Type'],
      headers: headers,
    );
  }

  /// 原生拦截 + 按需补头。
  ///
  /// `shouldInterceptRequest` 对**每条**子资源都会触发；若无条件补 Cookie，
  /// 每张图/每个脚本都要多一次 CookieManager 平台往返，显著拖慢页面加载。
  /// 因此先用媒体规则粗筛，只有真正进入候选的请求才调用 [augment]。
  Future<void> onNativeRequestAutoHeaders(
    WebResourceRequest request,
    Future<Map<String, String>> Function(Map<String, String> existing) augment,
  ) async {
    final url = request.url.toString();
    final existing = _stringHeaders(request.headers);
    final mime = existing['Content-Type'];
    if (SniffMediaRules.rejectReason(url, mimeType: mime) != null) {
      bridge.recordNative(
        url: url,
        pageTitle: currentUrl(),
        pageName: currentTitle(),
        mimeType: mime,
        headers: existing,
      );
      return;
    }
    final merged = await augment(existing);
    bridge.recordNative(
      url: url,
      pageTitle: currentUrl(),
      pageName: currentTitle(),
      mimeType: mime ?? merged['Content-Type'],
      headers: merged,
    );
  }

  /// JS Hook 上报的完整请求头（含 CookieManager 补全结果）。
  void onJsMessageWithHeaders(
    List<dynamic> arguments,
    Map<String, String> extra,
  ) {
    if (arguments.isEmpty || arguments.first is! Map) return;
    final map = (arguments.first as Map).cast<String, dynamic>();
    final kind = map['type']?.toString() ?? '';
    bridge.recordJs(
      url: map['url']?.toString() ?? '',
      pageTitle: currentUrl(),
      pageName: currentTitle(),
      mimeType: map['mime']?.toString(),
      fromMediaElement: kind == 'video',
      headers: {..._stringHeaders(map['headers']), ...extra},
    );
  }

  static Map<String, String> _stringHeaders(Object? raw) {
    if (raw is! Map) return const {};
    final result = <String, String>{};
    raw.forEach((key, value) {
      if (key != null && value != null) {
        result[key.toString()] = value.toString();
      }
    });
    return result;
  }

  /// 网页 `console.*` 输出（诊断页用）。
  void onConsole(ConsoleMessage message) {
    bridge.recordConsole(
      message.message,
      level: switch (message.messageLevel) {
        ConsoleMessageLevel.ERROR => 'ERROR',
        ConsoleMessageLevel.WARNING => 'WARN',
        ConsoleMessageLevel.DEBUG => 'DEBUG',
        ConsoleMessageLevel.TIP => 'TIP',
        _ => 'LOG',
      },
    );
  }

  /// 注册 JS 通道并注入嗅探脚本。
  ///
  /// 只注册一次：`addUserScript` 对本页及后续所有导航持续生效，若放在
  /// onLoadStart 里会逐页累积脚本。放在 onWebViewCreated 可保证首个真实页面
  /// 即覆盖 DOCUMENT_START；`forMainFrameOnly: false` 让内嵌 iframe 播放器也生效。
  Future<void> attach(
    InAppWebViewController controller, {
    bool blockWebRtc = true,
  }) async {
    controller.addJavaScriptHandler(
      handlerName: SniffJsHook.handlerName,
      callback: handleJsCapture,
    );
    if (blockWebRtc) {
      await controller.addUserScript(
        userScript: UserScript(
          source: WebRtcGuardScript.source,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        ),
      );
    }
    await controller.addUserScript(
      userScript: UserScript(
        source: SniffJsHook.source,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        forMainFrameOnly: false,
      ),
    );
  }

  /// JS Hook 上报：补当前站点 Cookie / Referer / UA 后再入候选。
  Future<void> handleJsCapture(List<dynamic> arguments) async {
    final payload = arguments.isNotEmpty && arguments.first is Map
        ? arguments.first as Map
        : const <Object?, Object?>{};
    final frameUrl = payload['pageUrl']?.toString();
    final extra = await headers.augment(
      pageUrl: frameUrl?.isNotEmpty == true ? frameUrl! : currentUrl(),
      userAgent: userAgent(),
    );
    onJsMessageWithHeaders(arguments, extra);
  }

  /// 原生拦截：候选请求才补头（见 [onNativeRequestAutoHeaders]）。
  Future<void> handleNativeCapture(WebResourceRequest request) =>
      onNativeRequestAutoHeaders(
        request,
        (existing) => headers.augment(
          pageUrl: currentUrl(),
          userAgent: userAgent(),
          existing: existing,
        ),
      );
}
