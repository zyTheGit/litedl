import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:litedl/features/browser/browser_back_policy.dart';
import 'package:litedl/features/browser/browser_cache_cleaner.dart'
    show clearBrowserCache, clearBrowserCookiesAndSiteData;
import 'package:litedl/features/browser/browser_page.dart';
import 'package:litedl/features/browser/exit_cleanup_dialog.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/downloads/downloads_page.dart';
import 'package:litedl/features/settings/app_lock_gate.dart';
import 'package:litedl/features/settings/settings_page.dart';
import 'package:litedl/features/settings/update_controller.dart';
import 'package:litedl/features/settings/update_prompt_host.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

class LiteDlApp extends StatefulWidget {
  const LiteDlApp({
    super.key,
    required this.controller,
    this.updateController,
    this.onExitApp,
    this.onClearBrowserCache,
    this.onClearBrowserCookies,
  });

  final DownloadsController controller;
  final UpdateController? updateController;
  final Future<void> Function()? onExitApp;
  final Future<void> Function()? onClearBrowserCache;
  final Future<void> Function()? onClearBrowserCookies;

  @override
  State<LiteDlApp> createState() => _LiteDlAppState();
}

class _LiteDlAppState extends State<LiteDlApp> {
  static final ThemeData _lightTheme = buildAppTheme(Brightness.light);
  static final ThemeData _darkTheme = buildAppTheme(Brightness.dark);
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  late ThemeMode _themeMode = widget.controller.themeMode;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant LiteDlApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      _themeMode = widget.controller.themeMode;
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    final next = widget.controller.themeMode;
    if (next != _themeMode) {
      setState(() => _themeMode = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LiteDL',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      themeMode: _themeMode,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      builder: (context, child) {
        final locked = AppLockGate(
          controller: widget.controller,
          child: child ?? const SizedBox.shrink(),
        );
        final updateController = widget.updateController;
        if (updateController == null) return locked;
        return UpdatePromptHost(
          controller: updateController,
          navigatorKey: _navigatorKey,
          child: locked,
        );
      },
      home: _MainShell(
        controller: widget.controller,
        updateController: widget.updateController,
        onExitApp: widget.onExitApp ?? SystemNavigator.pop,
        onClearBrowserCache: widget.onClearBrowserCache ?? clearBrowserCache,
        onClearBrowserCookies:
            widget.onClearBrowserCookies ?? clearBrowserCookiesAndSiteData,
      ),
    );
  }
}

class _MainShell extends StatefulWidget {
  const _MainShell({
    required this.controller,
    required this.updateController,
    required this.onExitApp,
    required this.onClearBrowserCache,
    required this.onClearBrowserCookies,
  });

  final DownloadsController controller;
  final UpdateController? updateController;
  final Future<void> Function() onExitApp;
  final Future<void> Function() onClearBrowserCache;
  final Future<void> Function() onClearBrowserCookies;

  @override
  State<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<_MainShell> {
  final BrowserBackHandle _browserBackHandle = BrowserBackHandle();
  int _tabIndex = 0;
  bool _exitInFlight = false;

  @override
  void dispose() {
    _browserBackHandle.dispose();
    super.dispose();
  }

  Future<void> _handleRootBack() async {
    if (_exitInFlight) return;
    if (_tabIndex == 1 && await _browserBackHandle.tryHandleBack()) {
      return;
    }
    if (!widget.controller.confirmExitCleanup) {
      await widget.onExitApp();
      return;
    }
    final historyCount = widget.controller.browserHistory.length;
    var cacheBytes = 0;
    try {
      cacheBytes = await widget.controller.getBrowserCacheBytes();
    } catch (_) {}
    if (!mounted) return;
    if (historyCount == 0 && cacheBytes == 0) {
      await widget.onExitApp();
      return;
    }
    _exitInFlight = true;
    try {
      final choice = await showExitCleanupDialog(
        context,
        historyCount: historyCount,
        cacheBytes: cacheBytes,
      );
      if (!mounted) return;
      switch (choice.action) {
        case ExitCleanupAction.cancel:
          return;
        case ExitCleanupAction.exitOnly:
          if (choice.dontAskAgain) {
            await widget.controller.setConfirmExitCleanup(false);
          }
          await widget.onExitApp();
        case ExitCleanupAction.clearAndExit:
          if (choice.dontAskAgain) {
            await widget.controller.setConfirmExitCleanup(false);
          }
          // 缓存、Cookie/站点数据与浏览记录三者独立清理：任一项失败都不阻断退出，
          // 但必须逐项尝试，避免"清理并退出"实际只清掉缓存。
          try {
            await widget.onClearBrowserCache();
          } catch (_) {}
          try {
            await widget.onClearBrowserCookies();
          } catch (_) {}
          await widget.controller.clearBrowserHistory();
          widget.controller.markBrowserCacheCleared();
          await widget.onExitApp();
      }
    } finally {
      _exitInFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    // 用 viewPadding（不随系统栏显隐变化）而不是 SafeArea 所用的 padding：
    // 播放器视图会切到 immersiveSticky 再切回 edgeToEdge，期间 padding 从
    // 状态栏高度变 0 又变回来，若按 padding 布局，列表页会在路由转场过程中
    // 被反复 resize，表现为"抖动"。viewPadding 在系统栏隐藏时仍保留真实遮挡
    // 高度，布局稳定；正常显示时它与 padding 相等，视觉无差别。
    final stablePadding = MediaQuery.viewPaddingOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.controller,
        widget.controller.browserHistory,
        _browserBackHandle.canConsumeBack,
      ]),
      builder: (context, _) {
        final browserNeedsBack =
            _tabIndex == 1 && _browserBackHandle.canConsumeBack.value;
        final exitNeedsCheck = widget.controller.confirmExitCleanup &&
            widget.controller.hasBrowserCleanupData;
        return PopScope(
          canPop: !(browserNeedsBack || exitNeedsCheck),
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) unawaited(_handleRootBack());
          },
          child: Scaffold(
            backgroundColor: colors.bgCanvas,
            body: Padding(
              padding: EdgeInsets.only(top: stablePadding.top),
              child: IndexedStack(
                index: _tabIndex,
                children: [
                  DownloadsPage(controller: widget.controller),
                  BrowserPage(
                    controller: widget.controller,
                    isActive: _tabIndex == 1,
                    backHandle: _browserBackHandle,
                  ),
                  SettingsPage(
                    controller: widget.controller,
                    updateController: widget.updateController,
                    isActive: _tabIndex == 2,
                  ),
                ],
              ),
            ),
            bottomNavigationBar: Container(
              decoration: BoxDecoration(
                color: colors.bgSurface,
                border: Border(top: BorderSide(color: colors.borderHairline)),
              ),
              child: Padding(
                padding: EdgeInsets.only(bottom: stablePadding.bottom),
                child: SizedBox(
                  height: 60,
                  child: Row(
                    children: [
                      _NavTab(
                        label: '下载',
                        icon: AppIconKind.download,
                        selected: _tabIndex == 0,
                        onTap: () => setState(() => _tabIndex = 0),
                      ),
                      _NavTab(
                        label: '嗅探',
                        icon: AppIconKind.globe,
                        selected: _tabIndex == 1,
                        onTap: () => setState(() => _tabIndex = 1),
                      ),
                      _NavTab(
                        label: '设置',
                        icon: AppIconKind.settings,
                        selected: _tabIndex == 2,
                        onTap: () {
                          setState(() => _tabIndex = 2);
                          widget.controller.refreshSystemStatus();
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NavTab extends StatelessWidget {
  const _NavTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final AppIconKind icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final color = selected ? colors.accent : colors.textMuted;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppIcon(icon, size: 22, color: color),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: AppTypography.metaMedium.copyWith(
                color: color,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
