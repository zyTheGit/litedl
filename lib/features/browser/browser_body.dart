import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:litedl/features/browser/browser_constants.dart';
import 'package:litedl/features/browser/browser_empty_state.dart';
import 'package:litedl/features/browser/browser_fullscreen_controller.dart';
import 'package:litedl/features/browser/browser_tab.dart';
import 'package:litedl/features/browser/browser_url_suggestions.dart';
import 'package:litedl/features/browser/browser_web_settings.dart';
import 'package:litedl/features/browser/sniff_floating_pill.dart';
import 'package:litedl/features/browser/webview_unavailable.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 嗅探页内容区：多标签 WebView 堆栈 + 活跃标签嗅探浮标 + 地址栏联想浮层。
///
/// 每个标签页保留自己的 WebView 实例与嗅探控制器；非活跃标签置于后台并由各自
/// 的生命周期守卫暂停媒体与定时器。标签内容以标签 id 作为 key 直接挂到 `Stack`，
/// 避免 `IndexedStack` 内部无 key 包装层在删除靠前标签时重建其余标签的 WebView。
class BrowserBody extends StatelessWidget {
  const BrowserBody({
    super.key,
    required this.tabs,
    required this.activeTab,
    required this.controller,
    required this.urlController,
    required this.urlFocus,
    required this.isDark,
    required this.isActive,
    required this.fullscreen,
    required this.onFocusUrlBar,
    required this.onOpenHistory,
    required this.onSubmit,
    required this.onOpenDrawer,
  });

  final List<BrowserTab> tabs;
  final BrowserTab activeTab;
  final DownloadsController controller;
  final TextEditingController urlController;
  final FocusNode urlFocus;
  final bool isDark;
  final bool isActive;
  final BrowserFullscreenController fullscreen;
  final VoidCallback onFocusUrlBar;
  final VoidCallback onOpenHistory;
  final ValueChanged<String> onSubmit;
  final VoidCallback onOpenDrawer;

  Widget _buildTabStack(BuildContext context) {
    final colors = context.appColors;
    return ColoredBox(
      color: colors.bgCanvas,
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final item in tabs)
            Offstage(
              key: ValueKey('browserTabContent_${item.id}'),
              offstage: !identical(item, activeTab),
              child: ExcludeFocus(
                excluding: !identical(item, activeTab),
                child: ExcludeSemantics(
                  excluding: !identical(item, activeTab),
                  child: _TabContent(
                    tab: item,
                    controller: controller,
                    isDark: isDark,
                    fullscreen: fullscreen,
                    onFocusUrlBar: onFocusUrlBar,
                    onOpenHistory: onOpenHistory,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: _buildTabStack(context)),
        if (!fullscreen.isFullscreen)
          Positioned.fill(
            child: SniffFloatingPill(
              sniff: activeTab.sniff,
              isActive: isActive,
              onTap: onOpenDrawer,
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: ListenableBuilder(
            listenable: Listenable.merge([
              urlFocus,
              urlController,
              controller.browserBookmarks,
              controller.browserHistory,
            ]),
            builder: (_, _) {
              final q = urlController.text.trim();
              if (!urlFocus.hasFocus || q.isEmpty) {
                return const SizedBox.shrink();
              }
              final items = buildUrlSuggestions(
                query: q,
                bookmarks: controller.browserBookmarks.items,
                history: controller.browserHistory.entries,
              );
              return BrowserUrlSuggestions(
                suggestions: items,
                onSelect: onSubmit,
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TabContent extends StatelessWidget {
  const _TabContent({
    required this.tab,
    required this.controller,
    required this.isDark,
    required this.fullscreen,
    required this.onFocusUrlBar,
    required this.onOpenHistory,
  });

  final BrowserTab tab;
  final DownloadsController controller;
  final bool isDark;
  final BrowserFullscreenController fullscreen;
  final VoidCallback onFocusUrlBar;
  final VoidCallback onOpenHistory;

  @override
  Widget build(BuildContext context) {
    if (!tab.webMounted) {
      return ListenableBuilder(
        listenable: Listenable.merge([
          controller,
          controller.browserHistory,
        ]),
        builder: (_, _) => BrowserEmptyState(
          historyCount: controller.browserHistory.length,
          onFocusUrlBar: onFocusUrlBar,
          onOpenHistory: onOpenHistory,
        ),
      );
    }
    // Widget 测试环境未注册原生 WebView 平台实现，降级为占位（真实设备始终可用）。
    if (InAppWebViewPlatform.instance == null) {
      return const WebViewUnavailable();
    }
    final settings = buildBrowserSettings(
      isDark: isDark,
      desktopMode: tab.desktopUaEnabled,
    );
    if (tab.desktopUaEnabled) settings.userAgent = kDesktopUserAgent;
    return InAppWebView(
      key: ValueKey('${tab.id}_${tab.epoch}'),
      initialSettings: settings,
      pullToRefreshController: tab.pullRefresh?.controller,
      onWebViewCreated: tab.attachWeb,
      onLoadStart: tab.load.onLoadStart,
      onLoadStop: (controller, url) =>
          tab.load.onLoadStop(controller, url, controller.getTitle),
      onProgressChanged: (_, progress) => tab.load.onProgressChanged(progress),
      onReceivedError: (_, request, _) {
        if (request.isForMainFrame != false) tab.load.finish();
      },
      onRenderProcessGone: (_, detail) => tab.load.onRenderProcessGone(detail),
      onRenderProcessUnresponsive: (_, _) async =>
          tab.load.onRenderProcessUnresponsive(),
      onCreateWindow: (controller, action) =>
          tab.navGate.onCreateWindow(action, controller),
      onEnterFullscreen: (controller) => unawaited(fullscreen.enter(controller)),
      onExitFullscreen: (_) => unawaited(fullscreen.exit()),
      onConsoleMessage: (controller, message) => tab.capture.onConsole(message),
      onUpdateVisitedHistory: tab.onVisitedHistory,
      shouldInterceptRequest: (controller, request) async {
        await tab.capture.handleNativeCapture(request);
        return null;
      },
      shouldOverrideUrlLoading: (controller, action) =>
          tab.navGate.onNavigation(action),
    );
  }
}
