import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:litedl/features/browser/browser_back_policy.dart';
import 'package:litedl/features/browser/browser_body.dart';
import 'package:litedl/features/browser/browser_constants.dart';
import 'package:litedl/features/browser/browser_fullscreen_controller.dart';
import 'package:litedl/features/browser/browser_overlays.dart';
import 'package:litedl/features/browser/browser_pull_refresh.dart';
import 'package:litedl/features/browser/browser_tab.dart';
import 'package:litedl/features/browser/browser_tab_manager.dart';
import 'package:litedl/features/browser/browser_tabs_sheet.dart';
import 'package:litedl/features/browser/browser_top_bar.dart';
import 'package:litedl/features/browser/url_input_normalizer.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 内置轻量浏览器 + 双层无侵入嗅探：原生 `shouldInterceptRequest` 旁路记录媒体请求，
/// `DOCUMENT_START` JS Hook 抓 fetch/XHR/<video>（见 [SniffJsHook]）；顶栏负责导航、
/// UA 切换、多标签页与嗅探入口，网页跟随 App 亮/暗主题，嗅探列表/过滤/预览/下载复用现有组件。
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
  late final BrowserFullscreenController _fullscreen;
  final BrowserTabManager _tabs = BrowserTabManager();
  final ValueNotifier<int> _tabsRevision = ValueNotifier<int>(0);
  final TextEditingController _urlController = TextEditingController();
  final FocusNode _urlFocus = FocusNode();
  bool _drawerOpen = false;
  bool? _lastDark;

  BrowserTab? get _activeTab => _tabs.active;

  @override
  void initState() {
    super.initState();
    _fullscreen = BrowserFullscreenController()..addListener(_syncBackHandle);
    widget.backHandle?.handleBack = _tryHandleBack;
    _urlController.text = browserUrlBarText(kBrowserBlankUrl);
    _tabs.add(_createTab());
  }

  BrowserTab _createTab() {
    late final BrowserTab tab;
    tab = BrowserTab(
      id: _tabs.nextId(), downloads: widget.controller,
      contextProvider: () => context,
      isTabActive: () => widget.isActive && identical(_activeTab, tab),
      isOverlayOpen: () => _drawerOpen, onAppPaused: _handleAppPaused,
      onExitFullscreen: () => unawaited(_fullscreen.exit()),
      onUrlChanged: (url) => _onTabUrlChanged(tab, url),
      onStateChanged: () {
        if (!mounted) return;
        _tabsRevision.value++;
        _syncBackHandle();
      },
    );
    return tab;
  }

  void _onTabUrlChanged(BrowserTab tab, String url) {
    widget.controller.markBrowserCacheDirty();
    if (!identical(_activeTab, tab)) return;
    if (url == kBrowserBlankUrl || url.isEmpty) {
      _urlController.clear();
      if (mounted) setState(() {});
      return;
    }
    _syncUrlBar(url);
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
      unawaited(_syncLifecycles());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colors = context.appColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final previous = _lastDark;
    _lastDark = isDark;
    final themeChanged = previous != null && previous != isDark;
    for (final tab in _tabs.tabs) {
      _ensurePullRefresh(tab);
      if (themeChanged) {
        unawaited(tab.pullRefresh!.updateColors(colors.accent, colors.bgSurface));
      }
    }
    if (themeChanged) {
      for (final tab in List<BrowserTab>.of(_tabs.tabs)) {
        if (tab.webMounted) unawaited(tab.applyTheme(isDark));
      }
    }
  }

  @override
  void dispose() {
    widget.backHandle?.handleBack = null;
    _fullscreen.removeListener(_syncBackHandle);
    _fullscreen.dispose();
    for (final tab in _tabs.tabs) {
      tab.dispose();
    }
    _tabs.clear();
    _tabsRevision.dispose();
    _urlController.dispose();
    _urlFocus.dispose();
    super.dispose();
  }

  void _ensurePullRefresh(BrowserTab tab) {
    if (tab.pullRefresh != null) return;
    final colors = context.appColors;
    tab.pullRefresh = BrowserPullRefresh(
      color: colors.accent,
      backgroundColor: colors.bgSurface,
      onRefresh: tab.onPullRefresh,
    );
  }

  void _handleAppPaused() {
    if (widget.controller.appLockEnabled && _fullscreen.isFullscreen) {
      unawaited(_fullscreen.exitViaBack(_activeTab?.web));
    }
  }

  Future<void> _syncLifecycles() async {
    for (final tab in List<BrowserTab>.of(_tabs.tabs)) {
      if (!tab.disposed) await tab.lifecycle.sync();
    }
  }

  /// 地址栏只在用户未编辑时跟随页面，避免覆盖正在输入的内容。
  void _syncUrlBar(String url) {
    if (!mounted || _urlFocus.hasFocus) return;
    final text = browserUrlBarText(url);
    if (_urlController.text == text) return;
    setState(() => _urlController.text = text);
  }

  void _syncBackHandle() {
    _fullscreen.syncBackHandle(widget.backHandle, canGoBack: _activeTab?.canGoBack ?? false);
    if (mounted) setState(() {});
  }

  Future<bool> _tryHandleBack() => _fullscreen.handleBack(
        _activeTab?.web,
        isActive: widget.isActive,
        goBack: () =>
            _activeTab?.stepHistory((w) => w.goBack()) ?? Future<void>.value(),
      );

  /// 系统返回键 / Android 左缘返回手势：独立挂载时兜底退出全屏或网页回退。
  Future<void> _onSystemBack() async {
    if (!await _tryHandleBack()) await SystemNavigator.pop();
  }

  Future<void> _openUrl(String url) async {
    final tab = _activeTab;
    if (tab == null) return;
    if (_urlController.text != url) _urlController.text = url;
    await tab.openUrl(url);
  }

  Future<void> _submit(String raw) async {
    final tab = _activeTab;
    if (tab == null) return;
    final url = UrlInputNormalizer.normalize(
      raw,
      desktopUa: tab.desktopUaEnabled,
      searchEngine: widget.controller.searchEngine,
    );
    if (url == null) return;
    _urlFocus.unfocus();
    await _openUrl(url);
  }

  void _focusUrlBar() {
    _urlFocus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _urlFocus.hasFocus) {
        SystemChannels.textInput.invokeMethod<void>('TextInput.show').ignore();
      }
    });
  }

  void _clearUrl() {
    _urlController.clear();
    _focusUrlBar();
  }

  Future<void> _onReloadPressed() async {
    await (_activeTab?.onReloadPressed() ?? Future<void>.value());
  }

  Future<void> _toggleUa() async {
    final tab = _activeTab;
    if (tab != null) await tab.setDesktopUa(!tab.desktopUaEnabled);
  }

  void _onSelectSearchEngine(SearchEngineConfig config) {
    final current = widget.controller.searchEngine;
    if (current == config) return;
    unawaited(widget.controller.updateSearchEngine(config));
    if (mounted) setState(() {});
  }  void _syncActiveBar() {
    final tab = _activeTab;
    if (tab == null) return;
    if (_urlFocus.hasFocus) _urlFocus.unfocus();
    final text = browserUrlBarText(tab.currentUrl);
    if (_urlController.text != text) _urlController.text = text;
  }

  void _syncTabChrome() {
    _tabsRevision.value++;
    _syncBackHandle();
    unawaited(_syncLifecycles());
  }

  void _selectTab(String id) {
    if (!_tabs.select(id)) return;
    unawaited(_fullscreen.exit());
    _syncActiveBar();
    _syncTabChrome();
  }

  void _createNewTab() {
    final tab = _createTab();
    _ensurePullRefresh(tab);
    setState(() => _tabs.add(tab));
    _urlFocus.unfocus();
    _urlController.clear();
    _syncTabChrome();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusUrlBar();
    });
  }

  void _closeTabById(String id) {
    final index = _tabs.tabs.indexWhere((tab) => tab.id == id);
    if (index >= 0) _closeTabAt(index);
  }

  void _closeTabAt(int index) {
    if (index < 0 || index >= _tabs.tabs.length) return;
    final tab = _tabs.tabs[index];
    if (_tabs.tabs.length == 1) {
      tab.closePage();
      return;
    }
    unawaited(_fullscreen.exit());
    tab.dispose();
    _tabs.removeAt(index);
    _syncActiveBar();
    _syncTabChrome();
  }

  void _openTabs() {
    _urlFocus.unfocus();
    unawaited(_withOverlaySuspended(() => showBrowserTabsSheet(
          context,
          tabsListenable: _tabsRevision,
          tabsProvider: _tabs.infos,
          onSelect: _selectTab,
          onClose: _closeTabById,
          onNewTab: _createNewTab,
        )));
  }

  Future<void> _openBookmarks() async {
    final tab = _activeTab;
    if (tab == null) return;
    final picked = await _withOverlaySuspended(() => pickBrowserBookmark(
          context, widget.controller,
          currentUrl: tab.webMounted ? tab.currentUrl : null,
          currentTitle: tab.session.pageTitle,
        ));
    if (picked != null && mounted) await _openUrl(picked);
  }

  void _openSearchEnginePicker() => unawaited(_withOverlaySuspended(
        () => openBrowserSearchEngineSheet(context, widget.controller),
      ));

  void _openHistory() => unawaited(_withOverlaySuspended(
        () => openBrowserHistorySheet(context, widget.controller, _openUrl),
      ));

  void _openDebug() {
    final tab = _activeTab;
    if (tab != null) openSniffDebugPage(context, tab);
  }

  Future<T?> _withOverlaySuspended<T>(Future<T?> Function() openSheet) async {
    _drawerOpen = true;
    unawaited(_syncLifecycles());
    try {
      return await openSheet();
    } finally {
      _drawerOpen = false;
      if (mounted) unawaited(_syncLifecycles());
    }
  }

  Future<void> _openDrawer() {
    final tab = _activeTab;
    if (tab == null) return Future<void>.value();
    return _withOverlaySuspended(() => openSniffPanel(context, tab, widget.controller));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final tab = _activeTab;
    if (tab == null) return const SizedBox.shrink();
    final body = Column(children: [
      BrowserTopBar(
        urlController: _urlController, urlFocusNode: _urlFocus,
        desktopUaEnabled: tab.desktopUaEnabled, canGoBack: tab.canGoBack,
        canGoForward: tab.canGoForward,
        sniff: tab.sniff, onSubmitted: _submit, onClearUrl: _clearUrl,
        onToggleUa: _toggleUa,
        onBack: () => tab.stepHistory((w) => w.goBack()),
        onForward: () => tab.stepHistory((w) => w.goForward()),
        onReload: _onReloadPressed, onOpenDebug: _openDebug,
        onOpenHistory: _openHistory, onOpenBookmarks: _openBookmarks,
        searchEngineLabel: widget.controller.searchEngine.activeLabel,
        searchEngine: widget.controller.searchEngine,
        onSelectSearchEngine: _onSelectSearchEngine,
        onOpenSearchEngine: _openSearchEnginePicker,
        bookmarkCount: widget.controller.browserBookmarks.items.length,
        historyCount: widget.controller.browserHistory.length,
        onOpenMore: _withOverlaySuspended, onOpenDrawer: _openDrawer,
        tabCount: _tabs.tabs.length, onOpenTabs: _openTabs,
      ),
      ListenableBuilder(
        listenable: tab.load.loading,
        builder: (_, _) => tab.load.loading.value
            ? LinearProgressIndicator(
                minHeight: 2,
                color: colors.accent,
                backgroundColor: colors.bgSecondary,
              )
            : const SizedBox.shrink(),
      ),
      Expanded(
        child: BrowserBody(
          tabs: _tabs.tabs, activeTab: tab,
          controller: widget.controller, urlController: _urlController,
          urlFocus: _urlFocus,
          isDark: _lastDark ?? Theme.of(context).brightness == Brightness.dark,
          isActive: widget.isActive, fullscreen: _fullscreen,
          onFocusUrlBar: _focusUrlBar, onOpenHistory: _openHistory,
          onSubmit: _submit, onOpenDrawer: _openDrawer,
        ),
      ),
    ]);
    if (widget.backHandle != null) return body;
    return PopScope(
      canPop: !(widget.isActive && (tab.canGoBack || _fullscreen.isFullscreen)),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onSystemBack();
      },
      child: body,
    );
  }
}
