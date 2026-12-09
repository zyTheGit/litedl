import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/browser/browser_constants.dart';
import 'package:litedl/features/browser/cross_domain_block_sheet.dart';
import 'package:litedl/features/browser/cross_domain_dialog.dart';
import 'package:litedl/features/browser/cross_domain_guard.dart';
import 'package:litedl/features/browser/sniff_capture_bridge.dart';

/// 把「协议白名单 + 跨站二次确认」接到 WebView 的两条导航入口上。
///
/// 为什么要两条：
/// - `shouldOverrideUrlLoading` 覆盖用户点击链接、表单提交这类导航，插件在 Java
///   侧先拦下、等 Dart 返回 ALLOW 后才 loadUrl（见 `InAppWebViewClient`），所以
///   拒绝时页面根本不会加载；
/// - JS `location` 跳转、`<meta refresh>`、302 重定向不经过上面那个回调，只能靠
///   `onLoadStart` 兜底——此时主文档已开始加载，拒绝只能回退上一页。
///
/// 多个导航可能并发到达（302 链），因此所有决策走同一条串行队列，避免同时
/// 弹出两个确认框、也避免第二个导航在用户回答前被静默放行。
class BrowserNavigationGate {
  BrowserNavigationGate({
    required this.guard,
    required this.confirmEnabled,
    required this.context,
    required this.onLog,
    this.onBlockDomain,
    this.blacklistProvider,
  });

  final CrossDomainGuard guard;

  /// 实时读取设置开关（关闭后立即生效），避免缓存值滞后。
  final bool Function() confirmEnabled;

  final BuildContext Function() context;
  final void Function(String message) onLog;

  /// 弹窗一键加黑：把用户确认后的关键字写进嗅探黑名单。
  final Future<void> Function(String keyword)? onBlockDomain;

  /// 实时读取嗅探黑名单规则；命中域名或同类主域的跨站跳转直接静默拦截。
  final List<FilterRule> Function()? blacklistProvider;

  List<FilterRule> _blacklist() =>
      blacklistProvider?.call() ?? const <FilterRule>[];

  Future<void> _tail = Future<void>.value();
  String? _lastAllowedUrl;

  void _rememberAllowed(String url) {
    final s = Uri.tryParse(url)?.scheme.toLowerCase();
    if (s == 'http' || s == 'https') _lastAllowedUrl = url;
  }

  /// `shouldOverrideUrlLoading`：先查协议白名单，再决定是否要用户确认。
  Future<NavigationActionPolicy> onNavigation(NavigationAction action) async {
    final uri = action.request.url;
    if (uri == null) return NavigationActionPolicy.ALLOW;
    final target = uri.toString();
    final scheme = uri.scheme.toLowerCase();
    if (!kInAppSchemes.contains(scheme)) {
      onLog('拦截外部协议 $scheme');
      return NavigationActionPolicy.CANCEL;
    }
    if (action.isForMainFrame == false) {
      return NavigationActionPolicy.ALLOW;
    }
    final blocked = await _serialize(() => _blockedByUser(target, uri.host));
    if (!blocked) _rememberAllowed(target);
    return blocked ? NavigationActionPolicy.CANCEL : NavigationActionPolicy.ALLOW;
  }

  /// `onCreateWindow`：拦截 `window.open` / `target="_blank"` 新窗口弹窗。
  /// 始终返回 `false`（不创建子 WebView）；用户取消时当前播放页完全不被打断。
  Future<bool> onCreateWindow(
    CreateWindowAction action,
    InAppWebViewController? web, {
    Future<void> Function(String url)? loadUrl,
  }) async {
    final uri = action.request.url;
    final target = uri?.toString() ?? '';
    if (uri == null || target.isEmpty || target == kBrowserBlankUrl) {
      onLog('拦截空白弹窗');
      return false;
    }
    final scheme = uri.scheme.toLowerCase();
    if (!kInAppSchemes.contains(scheme)) {
      onLog('拦截外部协议 $scheme');
      return false;
    }
    final blocked = await _serialize(() => _blockedByUser(target, uri.host));
    if (!blocked) {
      _rememberAllowed(target);
      if (loadUrl != null) {
        await loadUrl(target);
      } else {
        await web?.loadUrl(urlRequest: URLRequest(url: WebUri(target)));
      }
    }
    return false;
  }

  /// `onLoadStart` 兜底；返回 `false` 表示已回退，调用方不要再更新地址栏与历史。
  Future<bool> onDocumentStart(
    String url,
    InAppWebViewController web,
  ) async {
    guard.enabled = confirmEnabled();
    final verdict = guard.check(url, blacklist: _blacklist());
    final needsStop = verdict != CrossSiteVerdict.allow;
    if (needsStop) {
      // 等待用户确认或拦截回退前先暂停第三方加载，避免继续加载或冲掉原页。
      await web.stopLoading();
    }
    final uri = Uri.tryParse(url);
    final blocked = await _serialize(
      () => _blockedByUser(url, uri?.host ?? ''),
    );
    if (blocked) {
      await web.stopLoading();
      if (await web.canGoBack()) {
        await web.goBack();
      } else if (_lastAllowedUrl != null && _lastAllowedUrl != url) {
        await web.loadUrl(urlRequest: URLRequest(url: WebUri(_lastAllowedUrl!)));
      } else {
        await web.loadUrl(urlRequest: URLRequest(url: WebUri(kBrowserBlankUrl)));
      }
      return false;
    }
    guard.enter(url);
    _rememberAllowed(url);
    if (verdict == CrossSiteVerdict.ask) {
      await web.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
    }
    return true;
  }

  /// 地址栏输入 / 浏览记录点击等用户明确意图：放行且不再询问。
  void allowExplicit(String url) {
    guard.enabled = confirmEnabled();
    guard.check(url, userInitiated: true);
    _rememberAllowed(url);
  }

  Future<bool> _serialize(Future<bool> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// 需要确认时弹框；返回 `true` 表示已拦截（黑名单命中或用户拒绝），应阻止本次导航。
  Future<bool> _blockedByUser(String target, String targetHost) async {
    guard.enabled = confirmEnabled();
    final verdict = guard.check(target, blacklist: _blacklist());
    if (verdict == CrossSiteVerdict.allow) return false;
    if (verdict == CrossSiteVerdict.block) {
      onLog('黑名单自动拦截 ${SniffCaptureBridge.shortenUrl(target)}');
      return true;
    }
    final ctx = context();
    if (!ctx.mounted) {
      onLog('页面已销毁，跳过跳转确认');
      return true;
    }
    final promptHost = targetHost.isEmpty ? target : targetHost;
    final defaultKeyword =
        CrossDomainGuard.siteKeyOfHost(targetHost) ?? promptHost;
    final result = await showCrossDomainPrompt(
      ctx,
      fromHost: guard.currentSite,
      targetHost: promptHost,
      targetUrl: target,
    );
    if (result == CrossDomainPromptResult.proceed) {
      guard.enter(target);
      onLog('确认跨站跳转 ${SniffCaptureBridge.shortenUrl(target)}');
      return false;
    }
    if (result == CrossDomainPromptResult.blockDomain) {
      if (!ctx.mounted) return true;
      final keyword =
          await showBlockDomainSheet(ctx, defaultKeyword: defaultKeyword);
      if (keyword != null) {
        await onBlockDomain?.call(keyword);
        onLog('已加入黑名单 $keyword');
      }
    }
    onLog('已取消跨站跳转 ${SniffCaptureBridge.shortenUrl(target)}');
    return true;
  }
}
