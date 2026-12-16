import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:litedl/features/browser/browser_capture_handlers.dart';
import 'package:litedl/features/browser/browser_constants.dart';
import 'package:litedl/features/browser/browser_lifecycle_guard.dart';
import 'package:litedl/features/browser/browser_load_handlers.dart';
import 'package:litedl/features/browser/browser_navigation_gate.dart';
import 'package:litedl/features/browser/browser_pull_refresh.dart';
import 'package:litedl/features/browser/browser_web_settings.dart';
import 'package:litedl/features/browser/cross_domain_block_sheet.dart';
import 'package:litedl/features/browser/cross_domain_guard.dart';
import 'package:litedl/features/browser/sniff_capture_bridge.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/features/browser/sniff_debug_page.dart';
import 'package:litedl/features/browser/sniff_header_augmenter.dart';
import 'package:litedl/features/browser/sniff_page_session.dart';
import 'package:litedl/features/browser/url_input_normalizer.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';

/// 单个嗅探标签页的全部运行时状态：独立 WebView、嗅探候选、页面会话与导航守卫。
///
/// 从 `BrowserPage` 抽出，既支撑多标签页隔离，也避免继续向页面文件堆叠代码。
class BrowserTab {
  BrowserTab({
    required this.id,
    required this.downloads,
    required BuildContext Function() contextProvider,
    required bool Function() isTabActive,
    required bool Function() isOverlayOpen,
    required VoidCallback onAppPaused,
    required this.onExitFullscreen,
    required this.onUrlChanged,
    required this.onStateChanged,
  }) {
    final dl = downloads;
    sniff = SniffController(gateway: dl.gateway, downloads: dl);
    bridge = SniffCaptureBridge(sniff: sniff, log: debugLog);
    session = SniffPageSession(sniff: sniff, history: dl.browserHistory);
    headers = SniffHeaderAugmenter();
    capture = BrowserCaptureHandlers(
      bridge: bridge,
      currentUrl: () => currentUrl,
      currentTitle: () => session.pageTitle,
      headers: headers,
      userAgent: () =>
          desktopUaEnabled ? kDesktopUserAgent : kMobileUserAgent,
    );
    crossGuard = CrossDomainGuard(enabled: dl.confirmCrossSiteNavigation);
    navGate = BrowserNavigationGate(
      guard: crossGuard,
      confirmEnabled: () => dl.confirmCrossSiteNavigation,
      context: contextProvider,
      onLog: (message) => debugLog.add(SniffDebugKind.system, message),
      onBlockDomain: (keyword) =>
          blockDomainKeyword(contextProvider(), dl, keyword),
      blacklistProvider: () => dl.blacklist,
    );
    load = BrowserLoadHandlers(
      navGate: navGate,
      currentUrl: () => currentUrl,
      ignoreBlank: _ignoreBlank,
      isMounted: () => !disposed,
      onMainFrameStart: (target) {
        currentUrl = target;
        onUrlChanged(target);
        onStateChanged();
      },
      refreshHistory: refreshHistory,
      stopLoading: () => web?.stopLoading() ?? Future<void>.value(),
      onRendererGone: recreateWebView,
      onMainFrameStarted: session.onMainFrameStarted,
      onTitleResolved: (url, title) {
        session.onTitleResolved(url, title);
        onStateChanged();
      },
      log: bridge.recordSystem,
    )..loading.addListener(_onLoadingChanged);
    lifecycle = BrowserLifecycleGuard(
      isTabActive: isTabActive,
      control: () =>
          disposed || web == null ? null : InAppWebViewControl(web!),
      isOverlayOpen: isOverlayOpen,
      onAppPaused: onAppPaused,
    )..attach();
  }

  final String id;
  final DownloadsController downloads;
  final SniffDebugLog debugLog = SniffDebugLog();
  final VoidCallback onExitFullscreen;
  final void Function(String url) onUrlChanged;
  final VoidCallback onStateChanged;

  late final SniffController sniff;
  late final SniffCaptureBridge bridge;
  late final SniffPageSession session;
  late final SniffHeaderAugmenter headers;
  late final BrowserCaptureHandlers capture;
  late final CrossDomainGuard crossGuard;
  late final BrowserNavigationGate navGate;
  late final BrowserLoadHandlers load;
  late final BrowserLifecycleGuard lifecycle;

  BrowserPullRefresh? pullRefresh;
  InAppWebViewController? web;
  String currentUrl = kBrowserBlankUrl;
  String? pendingUrl;
  int epoch = 0;
  bool webMounted = false;
  bool desktopUaEnabled = false;
  bool canGoBack = false;
  bool canGoForward = false;
  bool disposed = false;

  String get displayTitle {
    final title = session.pageTitle.trim();
    if (title.isNotEmpty) return title;
    if (currentUrl.isEmpty || currentUrl == kBrowserBlankUrl) return '新标签页';
    final host = Uri.tryParse(currentUrl)?.host ?? '';
    return host.isNotEmpty ? host : currentUrl;
  }

  bool _ignoreBlank(WebUri? url) => shouldIgnoreBlankNavigation(
    url: url?.toString(),
    pendingUrl: pendingUrl,
    currentUrl: currentUrl,
    loading: load.loading.value,
  );

  void _onLoadingChanged() {
    if (!load.loading.value) pullRefresh?.endRefreshing();
  }

  Future<void> refreshHistory(InAppWebViewController controller) async {
    final back = await controller.canGoBack();
    final forward = await controller.canGoForward();
    if (disposed || (back == canGoBack && forward == canGoForward)) return;
    canGoBack = back;
    canGoForward = forward;
    onStateChanged();
  }

  Future<void> stepHistory(
    Future<void> Function(InAppWebViewController w) step,
  ) async {
    final current = web;
    if (current == null) return;
    await step(current);
    await refreshHistory(current);
  }

  Future<void> openUrl(String url) async {
    navGate.allowExplicit(url);
    currentUrl = url;
    final current = web;
    if (current == null) {
      webMounted = true;
      pendingUrl = url;
    }
    load.markLoading(InAppWebViewPlatform.instance != null);
    onUrlChanged(url);
    onStateChanged();
    if (current != null) {
      await current.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
    }
  }

  Future<void> attachWeb(InAppWebViewController controller) async {
    final createdEpoch = epoch;
    await capture.attach(controller, blockWebRtc: downloads.blockWebRtc);
    if (disposed || createdEpoch != epoch) return;
    web = controller;
    final pending = pendingUrl;
    pendingUrl = null;
    if (pending != null) {
      await controller.loadUrl(urlRequest: URLRequest(url: WebUri(pending)));
    }
    unawaited(lifecycle.sync());
  }

  Future<void> onVisitedHistory(
    InAppWebViewController controller,
    WebUri? url,
    bool? isReload,
  ) async {
    unawaited(refreshHistory(controller));
    if (_ignoreBlank(url)) return;
    final next = url?.toString() ?? '';
    if (next.isEmpty || next == currentUrl) return;
    currentUrl = next;
    onUrlChanged(next);
    onStateChanged();
    if (isReload != true) session.onInPageVisit(next);
  }

  Future<void> onReloadPressed() async {
    if (await load.stopIfLoading()) return;
    await web?.reload();
  }

  Future<void> onPullRefresh() async {
    final current = web;
    if (current == null || currentUrl == kBrowserBlankUrl) {
      pullRefresh?.endRefreshing();
      return;
    }
    try {
      await current.reload();
    } catch (_) {
      pullRefresh?.endRefreshing();
    }
  }

  Future<void> setDesktopUa(bool next) async {
    desktopUaEnabled = next;
    onStateChanged();
    final current = web;
    if (current == null) return;
    try {
      final settings = await current.getSettings();
      if (settings == null) return;
      settings.userAgent = next ? kDesktopUserAgent : kMobileUserAgent;
      applyBrowserViewportMode(settings, desktop: next);
      await current.setSettings(settings: settings);
      final target = next
          ? UrlInputNormalizer.toDesktopUrl(currentUrl)
          : UrlInputNormalizer.toMobileUrl(currentUrl);
      await (target != currentUrl
          ? current.loadUrl(urlRequest: URLRequest(url: WebUri(target)))
          : current.reload());
      debugLog.add(
        SniffDebugKind.system,
        next ? '切换桌面版 UA 并重载' : '切换手机版 UA 并重载',
      );
    } catch (e) {
      debugLog.add(SniffDebugKind.system, 'UA 切换失败', '$e');
    }
  }

  Future<void> applyTheme(bool isDark) async {
    final current = web;
    if (current == null) return;
    try {
      final settings = await current.getSettings();
      if (settings == null) return;
      applyBrowserDarkSettings(settings, isDark);
      await current.setSettings(settings: settings);
      if (disposed) return;
      await current.reload();
    } catch (e) {
      debugLog.add(SniffDebugKind.system, '同步 WebView 暗色失败', '$e');
    }
  }

  void recreateWebView() {
    if (disposed) return;
    onExitFullscreen();
    final url = currentUrl;
    final hasUrl = url.isNotEmpty && url != kBrowserBlankUrl;
    epoch++;
    web = null;
    webMounted = hasUrl;
    pendingUrl = hasUrl ? url : null;
    if (hasUrl) load.markLoading(true);
    onStateChanged();
  }

  void closePage() {
    onExitFullscreen();
    lifecycle.reset();
    session.onPageClosed();
    load.finish();
    epoch++;
    web = null;
    webMounted = false;
    pendingUrl = null;
    currentUrl = kBrowserBlankUrl;
    desktopUaEnabled = false;
    canGoBack = false;
    canGoForward = false;
    onUrlChanged(kBrowserBlankUrl);
    onStateChanged();
  }

  void dispose() {
    if (disposed) return;
    disposed = true;
    load.loading.removeListener(_onLoadingChanged);
    lifecycle.detach();
    pullRefresh?.dispose();
    load.dispose();
    sniff.dispose();
    debugLog.dispose();
  }
}
