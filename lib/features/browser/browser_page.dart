import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:litedl/features/browser/browser_back_policy.dart';
import 'package:litedl/features/browser/browser_bookmarks_sheet.dart';
import 'package:litedl/features/browser/browser_capture_handlers.dart';
import 'package:litedl/features/browser/browser_constants.dart';
import 'package:litedl/features/browser/browser_empty_state.dart';
import 'package:litedl/features/browser/browser_fullscreen_controller.dart';
import 'package:litedl/features/browser/browser_history_sheet.dart';
import 'package:litedl/features/browser/browser_lifecycle_guard.dart';
import 'package:litedl/features/browser/browser_load_handlers.dart';
import 'package:litedl/features/browser/browser_more_sheet.dart';
import 'package:litedl/features/browser/browser_navigation_gate.dart';
import 'package:litedl/features/browser/browser_pull_refresh.dart';
import 'package:litedl/features/browser/browser_top_bar.dart';
import 'package:litedl/features/browser/browser_url_suggestions.dart';
import 'package:litedl/features/browser/browser_web_settings.dart';
import 'package:litedl/features/browser/cross_domain_block_sheet.dart';
import 'package:litedl/features/browser/cross_domain_guard.dart';
import 'package:litedl/features/browser/sniff_capture_bridge.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/features/browser/sniff_debug_page.dart';
import 'package:litedl/features/browser/sniff_drawer.dart';
import 'package:litedl/features/browser/sniff_floating_pill.dart';
import 'package:litedl/features/browser/sniff_header_augmenter.dart';
import 'package:litedl/features/browser/sniff_js_hook.dart';
import 'package:litedl/features/browser/sniff_page_session.dart';
import 'package:litedl/features/browser/url_input_normalizer.dart';
import 'package:litedl/features/browser/webview_unavailable.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 内置轻量浏览器 + 双层无侵入嗅探：原生 `shouldInterceptRequest` 旁路记录媒体请求，
/// `DOCUMENT_START` JS Hook 抓 fetch/XHR/<video>（见 [SniffJsHook]）；顶栏负责导航、
/// UA 切换与嗅探入口，网页跟随 App 亮/暗主题，嗅探列表/过滤/预览/下载复用现有组件。
class BrowserPage extends StatefulWidget {
  const BrowserPage({
    super.key,
    required this.controller,
    this.isActive = true,
    this.backHandle,
  });

  final DownloadsController controller;

  /// 当前是否停留在嗅探 Tab。`IndexedStack` 下本页不会被销毁，若不区分会把
  /// 其它 Tab 的返回键也一起吞掉（见 [resolveBrowserBackIntent]）。
  final bool isActive;
  final BrowserBackHandle? backHandle;

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  late final SniffController _sniff;
  late final SniffDebugLog _debugLog;
  late final SniffCaptureBridge _bridge;
  late final BrowserCaptureHandlers _capture;
  late final SniffHeaderAugmenter _headers;
  late final CrossDomainGuard _crossGuard;
  late final BrowserNavigationGate _navGate;
  late final BrowserLoadHandlers _load;
  late final BrowserLifecycleGuard _lifecycle;
  late final BrowserFullscreenController _fullscreen;

  /// 浏览记录与设置页共用 [DownloadsController] 里同一份日志；页面生命周期收口在 session。
  late final SniffPageSession _session;

  InAppWebViewController? _web;
  BrowserPullRefresh? _pullRefresh;
  final TextEditingController _urlController = TextEditingController();
  final FocusNode _urlFocus = FocusNode();
  String _currentUrl = kBrowserBlankUrl;
  String? _pendingUrl;
  int _epoch = 0;
  bool _webMounted = false;
  bool _drawerOpen = false;
  bool _desktopUaEnabled = false;
  bool _canGoBack = false;
  bool _canGoForward = false;
  bool? _lastDark;

  @override
  void initState() {
    super.initState();
    _debugLog = SniffDebugLog();
    _sniff = SniffController(gateway: widget.controller.gateway, downloads: widget.controller);
    _bridge = SniffCaptureBridge(sniff: _sniff, log: _debugLog);
    _session = SniffPageSession(sniff: _sniff, history: widget.controller.browserHistory);
    _headers = SniffHeaderAugmenter();
    _capture = BrowserCaptureHandlers(
      bridge: _bridge,
      currentUrl: () => _currentUrl,
      currentTitle: () => _session.pageTitle,
      headers: _headers,
      userAgent: () => _desktopUaEnabled ? kDesktopUserAgent : kMobileUserAgent,
    );
    _crossGuard = CrossDomainGuard(enabled: widget.controller.confirmCrossSiteNavigation);
    _navGate = BrowserNavigationGate(
      guard: _crossGuard,
      confirmEnabled: () => widget.controller.confirmCrossSiteNavigation,
      context: () => context,
      onLog: (message) => _debugLog.add(SniffDebugKind.system, message),
      onBlockDomain: (keyword) => blockDomainKeyword(context, widget.controller, keyword),
      blacklistProvider: () => widget.controller.blacklist,
    );
    _fullscreen = BrowserFullscreenController()..addListener(_syncBackHandle);
    widget.backHandle?.handleBack = _tryHandleBack;
    _load = BrowserLoadHandlers(
      navGate: _navGate,
      currentUrl: () => _currentUrl,
      ignoreBlank: _ignoreBlank,
      isMounted: () => mounted,
      onMainFrameStart: (target) {
        setState(() => _currentUrl = target);
        _syncUrlBar(target);
        widget.controller.markBrowserCacheDirty();
      },
      refreshHistory: _refreshHistory,
      stopLoading: () => _web?.stopLoading() ?? Future<void>.value(),
      onRendererGone: _recreateWebView,
      onMainFrameStarted: _session.onMainFrameStarted,
      onTitleResolved: _session.onTitleResolved,
      log: _bridge.recordSystem,
    )..loading.addListener(_onLoadingChanged);
    _lifecycle = BrowserLifecycleGuard(
      isTabActive: () => widget.isActive,
      control: () => _web == null ? null : InAppWebViewControl(_web!),
      isOverlayOpen: () => _drawerOpen,
      onAppPaused: () {
        if (widget.controller.appLockEnabled && _fullscreen.isFullscreen) {
          unawaited(_fullscreen.exitViaBack(_web));
        }
      },
    )..attach();
    _urlController.text = browserUrlBarText(kBrowserBlankUrl);
  }

  @override
  void didUpdateWidget(covariant BrowserPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.backHandle != widget.backHandle) {
      oldWidget.backHandle?.handleBack = null;
      widget.backHandle?.handleBack = _tryHandleBack;
      _syncBackHandle();
    }
    if (oldWidget.isActive != widget.isActive) {
      if (!widget.isActive) unawaited(_fullscreen.exit());
      unawaited(_lifecycle.sync());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colors = context.appColors;
    // 亮/暗主题切换时同步 WebView 暗化策略与下拉刷新配色。
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final previous = _lastDark;
    _lastDark = isDark;
    if (_pullRefresh == null) {
      _pullRefresh = BrowserPullRefresh(
        color: colors.accent,
        backgroundColor: colors.bgSurface,
        onRefresh: _onPullRefresh,
      );
    } else if (previous != isDark) {
      unawaited(_pullRefresh!.updateColors(colors.accent, colors.bgSurface));
    }
    if (previous != null && previous != isDark) _applyWebViewTheme(isDark);
  }

  @override
  void dispose() {
    widget.backHandle?.handleBack = null;
    _fullscreen.removeListener(_syncBackHandle);
    _fullscreen.dispose();
    _lifecycle.detach();
    _pullRefresh?.dispose();
    _load.loading.removeListener(_onLoadingChanged);
    _load.dispose();
    _sniff.dispose();
    _debugLog.dispose();
    _urlController.dispose();
    _urlFocus.dispose();
    super.dispose();
  }

  void _onLoadingChanged() {
    if (!_load.loading.value) _pullRefresh?.endRefreshing();
  }

  /// 地址栏只在用户未编辑时跟随页面，避免覆盖正在输入的内容。
  void _syncUrlBar(String url) {
    if (!mounted || _urlFocus.hasFocus) return;
    final text = browserUrlBarText(url);
    if (_urlController.text == text) return;
    setState(() => _urlController.text = text);
  }
  bool _ignoreBlank(WebUri? url) => shouldIgnoreBlankNavigation(url: url?.toString(), pendingUrl: _pendingUrl, currentUrl: _currentUrl, loading: _load.loading.value);

  // ------------------------------------------------------------ 动作

  void _syncBackHandle() {
    _fullscreen.syncBackHandle(widget.backHandle, canGoBack: _canGoBack);
    if (mounted) setState(() {});
  }

  /// 历史栈变化后刷新前进/后退可用性；顶栏置灰与系统返回决策都依赖它。
  Future<void> _refreshHistory(InAppWebViewController web) async {
    final back = await web.canGoBack(), forward = await web.canGoForward();
    if (!mounted || (back == _canGoBack && forward == _canGoForward)) return;
    setState(() { _canGoBack = back; _canGoForward = forward; });
    _fullscreen.syncBackHandle(widget.backHandle, canGoBack: back);
  }

  Future<void> _stepHistory(Future<void> Function(InAppWebViewController w) step) async {
    final web = _web;
    if (web == null) return;
    await step(web);
    await _refreshHistory(web);
  }

  Future<bool> _tryHandleBack() => _fullscreen.handleBack(
        _web,
        isActive: widget.isActive,
        goBack: () => _stepHistory((w) => w.goBack()),
      );

  /// 系统返回键 / Android 左缘返回手势：独立挂载时兜底退出全屏或网页回退。
  Future<void> _onSystemBack() async {
    if (!await _tryHandleBack()) await SystemNavigator.pop();
  }

  Future<void> _openUrl(String url) async {
    // 用户明确输入的地址不打断：直接记入已访问，后续同站导航不再询问。
    _navGate.allowExplicit(url);
    widget.controller.markBrowserCacheDirty();
    final web = _web;
    setState(() {
      if (_urlController.text != url) _urlController.text = url;
      _currentUrl = url;
      if (web == null) { _webMounted = true; _pendingUrl = url; }
    });
    _load.markLoading(InAppWebViewPlatform.instance != null);
    if (web != null) await web.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
  }

  Future<void> _submit(String raw) async {
    final url = UrlInputNormalizer.normalize(
      raw,
      desktopUa: _desktopUaEnabled,
      searchEngine: widget.controller.searchEngine,
    );
    if (url == null) return;
    _urlFocus.unfocus();
    await _openUrl(url);
  }

  /// 一键清空地址栏，并把焦点交回输入框方便直接重输。
  void _focusUrlBar() {
    _urlFocus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _urlFocus.hasFocus) {
        SystemChannels.textInput.invokeMethod<void>('TextInput.show').ignore();
      }
    });
  }

  void _clearUrl() { _urlController.clear(); _focusUrlBar(); }

  /// 刷新键：加载中先「停止」，避免用户只能狂点页面来打断卡住的加载。
  Future<void> _onReloadPressed() async {
    if (await _load.stopIfLoading()) return;
    await _web?.reload();
  }

  /// 渲染进程被杀后重建容器：WebView 实例已不可用，只能换新实例重进当前页。
  void _recreateWebView() {
    unawaited(_fullscreen.exit());
    final url = _currentUrl;
    final hasUrl = url.isNotEmpty && url != kBrowserBlankUrl;
    setState(() {
      _epoch++; _web = null; _webMounted = hasUrl; _pendingUrl = hasUrl ? url : null;
    });
    if (hasUrl) _load.markLoading(true);
  }

  /// 关闭当前页面：卸载 WebView 实例（释放内存并停止加载、历史栈归零），回到空态引导。
  void _closePage() {
    unawaited(_fullscreen.exit());
    _lifecycle.reset();
    _session.onPageClosed();
    _load.finish();
    _urlController.clear();
    setState(() {
      _epoch++; _web = null; _webMounted = false; _pendingUrl = null;
      _currentUrl = kBrowserBlankUrl; _desktopUaEnabled = false; _canGoBack = _canGoForward = false;
    });
    _syncBackHandle();
  }

  Future<void> _openBookmarks() async {
    final picked = await _withOverlaySuspended(() => showBrowserBookmarksSheet(
          context, widget.controller.browserBookmarks,
          currentUrl: _webMounted ? _currentUrl : null, currentTitle: _session.pageTitle));
    if (picked != null && mounted) await _openUrl(picked);
  }

  void _openSearchEnginePicker() =>
      unawaited(_withOverlaySuspended(() => showSearchEngineSheet(context, widget.controller)));

  void _openHistory() =>
      unawaited(_withOverlaySuspended(() => showBrowserHistorySheet(context, history: _session.history, onOpen: _openUrl)));

  Future<void> _toggleUa() async {
    final next = !_desktopUaEnabled;
    setState(() => _desktopUaEnabled = next);
    final web = _web;
    if (web == null) return;
    try {
      final settings = await web.getSettings();
      if (settings == null) return;
      settings.userAgent = next ? kDesktopUserAgent : kMobileUserAgent;
      applyBrowserViewportMode(settings, desktop: next);
      await web.setSettings(settings: settings);
      final target = next ? UrlInputNormalizer.toDesktopUrl(_currentUrl) : UrlInputNormalizer.toMobileUrl(_currentUrl);
      await (target != _currentUrl ? web.loadUrl(urlRequest: URLRequest(url: WebUri(target))) : web.reload());
      _debugLog.add(SniffDebugKind.system, next ? '切换桌面版 UA 并重载' : '切换手机版 UA 并重载');
    } catch (e) { _debugLog.add(SniffDebugKind.system, 'UA 切换失败', '$e'); }
  }

  /// 让网页跟随 App 亮/暗主题；渐进式方案见 [applyBrowserDarkSettings]。
  Future<void> _applyWebViewTheme(bool isDark) async {
    final web = _web;
    if (web == null) return;
    try {
      final settings = await web.getSettings();
      if (settings == null) return;
      applyBrowserDarkSettings(settings, isDark);
      await web.setSettings(settings: settings);
      if (mounted) await web.reload();
    } catch (e) { _debugLog.add(SniffDebugKind.system, '同步 WebView 暗色失败', '$e'); }
  }

  Future<void> _onPullRefresh() async {
    final web = _web;
    if (web == null || _currentUrl == kBrowserBlankUrl) { _pullRefresh?.endRefreshing(); return; }
    try { await web.reload(); } catch (_) { _pullRefresh?.endRefreshing(); }
  }

  void _openDebug() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => SniffDebugPage(
          log: _debugLog, sniff: _sniff, web: _web, currentUrl: _currentUrl,
          uaLabel: _desktopUaEnabled ? '桌面版' : '手机版',
          uaValue: _desktopUaEnabled ? kDesktopUserAgent : kMobileUserAgent)));

  Future<T?> _withOverlaySuspended<T>(Future<T?> Function() openSheet) async {
    _drawerOpen = true;
    unawaited(_lifecycle.sync());
    try {
      return await openSheet();
    } finally {
      _drawerOpen = false;
      if (mounted) unawaited(_lifecycle.sync());
    }
  }

  Future<void> _openDrawer() =>
      _withOverlaySuspended(() => showSniffDrawer(context, sniff: _sniff, downloads: widget.controller));

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final body = Column(children: [
        BrowserTopBar(
          urlController: _urlController, urlFocusNode: _urlFocus,
          desktopUaEnabled: _desktopUaEnabled, canGoBack: _canGoBack,
          canGoForward: _canGoForward, canClosePage: _webMounted || _currentUrl != kBrowserBlankUrl,
          sniff: _sniff, onSubmitted: _submit, onClearUrl: _clearUrl,
          onClosePage: _closePage, onToggleUa: _toggleUa,
          onBack: () => _stepHistory((w) => w.goBack()),
          onForward: () => _stepHistory((w) => w.goForward()),
          onReload: _onReloadPressed, onOpenDebug: _openDebug,
          onOpenHistory: _openHistory, onOpenBookmarks: _openBookmarks,
          searchEngineLabel: widget.controller.searchEngine.mode.label,
          onOpenSearchEngine: _openSearchEnginePicker,
          bookmarkCount: widget.controller.browserBookmarks.items.length,
          historyCount: _session.history.length,
          onOpenMore: _withOverlaySuspended,
          onOpenDrawer: _openDrawer,
        ),
        ListenableBuilder(
          listenable: _load.loading,
          builder: (_, _) => _load.loading.value
              ? LinearProgressIndicator(minHeight: 2, color: colors.accent, backgroundColor: colors.bgSecondary)
              : const SizedBox.shrink(),
        ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: colors.bgCanvas, child: _buildWebView())),
              if (!_fullscreen.isFullscreen)
                Positioned.fill(child: SniffFloatingPill(sniff: _sniff, isActive: widget.isActive, onTap: _openDrawer)),
              Positioned(
                left: 0, right: 0, top: 0,
                child: ListenableBuilder(
                  listenable: Listenable.merge([_urlFocus, _urlController, widget.controller.browserBookmarks, _session.history]),
                  builder: (_, _) {
                    final q = _urlController.text.trim();
                    if (!_urlFocus.hasFocus || q.isEmpty) return const SizedBox.shrink();
                    final items = buildUrlSuggestions(query: q, bookmarks: widget.controller.browserBookmarks.items, history: _session.history.entries);
                    return BrowserUrlSuggestions(suggestions: items, onSelect: _submit);
                  },
                ),
              ),
            ],
          ),
        ),
      ]);
    if (widget.backHandle != null) return body;
    return PopScope(
      canPop: !(widget.isActive && (_canGoBack || _fullscreen.isFullscreen)),
      onPopInvokedWithResult: (didPop, _) { if (!didPop) _onSystemBack(); },
      child: body,
    );
  }

  Widget _buildWebView() {
    if (!_webMounted) {
      return ListenableBuilder(
        listenable: Listenable.merge([widget.controller, _session.history]),
        builder: (_, _) => BrowserEmptyState(
          historyCount: _session.history.length,
          onFocusUrlBar: _focusUrlBar, onOpenHistory: _openHistory,
        ),
      );
    }
    // Widget 测试环境未注册原生 WebView 平台实现，降级为占位（真实设备始终可用）。
    if (InAppWebViewPlatform.instance == null) return const WebViewUnavailable();
    final settings = buildBrowserSettings(
      isDark: _lastDark ?? Theme.of(context).brightness == Brightness.dark,
      desktopMode: _desktopUaEnabled,
    );
    if (_desktopUaEnabled) settings.userAgent = kDesktopUserAgent;
    final epoch = _epoch;
    return InAppWebView(
      key: ValueKey(epoch),
      initialSettings: settings,
      pullToRefreshController: _pullRefresh?.controller,
      onWebViewCreated: (controller) async {
        await _capture.attach(controller, blockWebRtc: widget.controller.blockWebRtc);
        if (!mounted || epoch != _epoch) return;
        _web = controller;
        final pending = _pendingUrl; _pendingUrl = null;
        if (pending != null) await controller.loadUrl(urlRequest: URLRequest(url: WebUri(pending)));
        unawaited(_lifecycle.sync());
      },
      onLoadStart: _load.onLoadStart,
      onLoadStop: (controller, url) => _load.onLoadStop(controller, url, controller.getTitle),
      onProgressChanged: (_, progress) => _load.onProgressChanged(progress),
      onReceivedError: (_, request, _) { if (request.isForMainFrame != false) _load.finish(); },
      onRenderProcessGone: (_, detail) => _load.onRenderProcessGone(detail),
      onRenderProcessUnresponsive: (_, _) async => _load.onRenderProcessUnresponsive(),
      onCreateWindow: (controller, action) => _navGate.onCreateWindow(action, controller),
      onEnterFullscreen: (controller) => unawaited(_fullscreen.enter(controller)),
      onExitFullscreen: (_) => unawaited(_fullscreen.exit()),
      onConsoleMessage: (controller, message) => _capture.onConsole(message),
      onUpdateVisitedHistory: (controller, url, isReload) {
        _refreshHistory(controller);
        if (_ignoreBlank(url)) return;
        final next = url?.toString() ?? '';
        if (next.isEmpty || next == _currentUrl) return;
        setState(() => _currentUrl = next);
        _syncUrlBar(next);
        if (isReload != true) _session.onInPageVisit(next);
      },
      shouldInterceptRequest: (controller, request) async { await _capture.handleNativeCapture(request); return null; },
      shouldOverrideUrlLoading: (controller, action) => _navGate.onNavigation(action),
    );
  }
}
