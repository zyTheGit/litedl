import 'dart:async';

import 'package:flutter/material.dart';
import 'package:litedl/features/browser/browser_cache_cleaner.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/settings/download_settings_section.dart';
import 'package:litedl/features/settings/filter_rules_transfer_actions.dart';
import 'package:litedl/features/settings/network_settings_section.dart';
import 'package:litedl/features/settings/settings_anchor_bar.dart';
import 'package:litedl/features/settings/sniff_settings_section.dart';
import 'package:litedl/features/settings/system_settings_section.dart';
import 'package:litedl/features/settings/update_controller.dart';
import 'package:litedl/features/settings/update_settings_section.dart';
import 'package:litedl/shared/theme/app_theme.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.controller,
    this.updateController,
    this.isActive = false,
  });

  final DownloadsController controller;
  final UpdateController? updateController;
  final bool isActive;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    with WidgetsBindingObserver {
  final _scrollController = ScrollController();
  final _viewportKey = GlobalKey();
  final Map<SettingsSectionId, GlobalKey> _sectionKeys = {
    for (final id in SettingsSectionId.values) id: GlobalKey(),
  };

  SettingsSectionId _activeSection = SettingsSectionId.download;
  int _scrollSeq = 0;
  bool _programmaticScrolling = false;
  int _cacheRefreshToken = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      unawaited(widget.controller.verifySaveDirAccess());
      setState(() => _cacheRefreshToken++);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.controller.refreshSystemStatus();
      unawaited(widget.controller.verifySaveDirAccess());
      if (mounted) setState(() => _cacheRefreshToken++);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _showNotice(BuildContext context, String msg) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickSaveDirectory(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final uri = await widget.controller.pickSaveDirectory();
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text(uri == null ? '已取消选择保存目录' : '已切换自定义保存目录')),
    );
  }

  Future<void> _openBatterySettings(BuildContext context) async {
    try {
      await widget.controller.openBatteryOptimizationSettings();
    } catch (_) {
      if (!context.mounted) return;
      _showNotice(context, '无法打开系统电池设置，请在系统应用信息中手动调整');
    }
  }

  Future<void> _toggleAppLock(BuildContext context, bool value) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await widget.controller.setAppLockEnabled(value);
    if (!mounted) return;
    switch (result) {
      case AppLockToggleResult.updated:
        messenger.showSnackBar(
          SnackBar(content: Text(value ? '应用锁已开启' : '应用锁已关闭')),
        );
      case AppLockToggleResult.cancelled:
        break;
      case AppLockToggleResult.unavailable:
        messenger.showSnackBar(
          const SnackBar(content: Text('设备未设置锁屏或指纹，无法开启应用锁')),
        );
    }
  }

  double? _sectionTopOffset(SettingsSectionId id) {
    final sectionCtx = _sectionKeys[id]?.currentContext;
    final viewportCtx = _viewportKey.currentContext;
    if (sectionCtx == null || viewportCtx == null) return null;
    final sectionBox = sectionCtx.findRenderObject() as RenderBox?;
    final viewportBox = viewportCtx.findRenderObject() as RenderBox?;
    if (sectionBox == null || viewportBox == null) return null;
    if (!sectionBox.attached || !viewportBox.attached) return null;
    final dy = sectionBox.localToGlobal(Offset.zero, ancestor: viewportBox).dy;
    return dy + _scrollController.offset;
  }

  void _scrollToSection(SettingsSectionId id) {
    if (_activeSection != id) {
      setState(() => _activeSection = id);
    }
    if (!_scrollController.hasClients) return;
    final top = _sectionTopOffset(id);
    if (top == null) return;
    final target =
        (top - 12).clamp(0.0, _scrollController.position.maxScrollExtent);

    final seq = ++_scrollSeq;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scrollController.jumpTo(target);
      return;
    }

    _programmaticScrolling = true;
    unawaited(
      _scrollController
          .animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      )
          .whenComplete(() {
        if (_scrollSeq == seq) {
          _programmaticScrolling = false;
        }
      }),
    );
  }

  void _onScroll() {
    if (_programmaticScrolling || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final offset = pos.pixels;
    SettingsSectionId next;
    if (pos.maxScrollExtent > 0 && offset >= pos.maxScrollExtent - 16) {
      next = SettingsSectionId.system;
    } else {
      next = SettingsSectionId.download;
      final threshold = offset + 36;
      for (final id in SettingsSectionId.values) {
        final top = _sectionTopOffset(id);
        if (top != null && top <= threshold) {
          next = id;
        }
      }
    }
    if (next != _activeSection && mounted) {
      setState(() => _activeSection = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final ctrl = widget.controller;
    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
        final cfg = ctrl.config;
        return Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              color: colors.bgSurface,
              child: Text(
                '设置',
                style: AppTypography.title.copyWith(color: colors.textPrimary),
              ),
            ),
            SettingsAnchorBar(
              key: const Key('settingsAnchorBar'),
              activeSection: _activeSection,
              onSelect: _scrollToSection,
            ),
            Expanded(
              child: SingleChildScrollView(
                key: _viewportKey,
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    KeyedSubtree(
                      key: _sectionKeys[SettingsSectionId.download],
                      child: DownloadSettingsSection(
                        config: cfg,
                        onUpdateConfig: ctrl.updateConfig,
                        onPickSaveDirectory: () => _pickSaveDirectory(context),
                        onShowNotice: (msg) => _showNotice(context, msg),
                      ),
                    ),
                    const SizedBox(height: 16),
                    KeyedSubtree(
                      key: _sectionKeys[SettingsSectionId.sniff],
                      child: SniffSettingsSection(
                        blacklist: ctrl.blacklist,
                        whitelist: ctrl.whitelist,
                        onAddRule: (isBlack, kw) => ctrl.addFilterRule(
                          isBlacklist: isBlack,
                          keyword: kw,
                        ),
                        onToggleRule: (isBlack, id) => ctrl.toggleFilterRule(
                          isBlacklist: isBlack,
                          id: id,
                        ),
                        onRemoveRule: (isBlack, id) => ctrl.removeFilterRule(
                          isBlacklist: isBlack,
                          id: id,
                        ),
                        confirmCrossSiteNavigation:
                            ctrl.confirmCrossSiteNavigation,
                        onConfirmChanged: ctrl.setConfirmCrossSiteNavigation,
                        historyCount: ctrl.browserHistory.length,
                        loadCacheBytes: ctrl.getBrowserCacheBytes,
                        cacheRefreshToken: _cacheRefreshToken,
                        confirmExitCleanup: ctrl.confirmExitCleanup,
                        onConfirmExitCleanupChanged: ctrl.setConfirmExitCleanup,
                        clipboardLinkDetection: ctrl.clipboardLinkDetection,
                        onClipboardLinkDetectionChanged:
                            ctrl.setClipboardLinkDetection,
                        onClearBrowserData: () async {
                          await clearBrowserCache();
                          await ctrl.clearBrowserHistory();
                          ctrl.markBrowserCacheCleared();
                        },
                        onClearCookies: clearBrowserCookiesAndSiteData,
                        searchEngine: ctrl.searchEngine,
                        onSearchEngineChanged: ctrl.updateSearchEngine,
                        onExportRules: () => exportFilterRules(context, ctrl),
                        onImportRules: () => importFilterRules(context, ctrl),
                        onLoadAdPreset: () =>
                            loadAdvertisingRulePreset(context, ctrl),
                      ),
                    ),
                    const SizedBox(height: 16),
                    KeyedSubtree(
                      key: _sectionKeys[SettingsSectionId.network],
                      child: NetworkSettingsSection(
                        wifiOnly: cfg.wifiOnly,
                        onWifiOnlyChanged: (v) =>
                            ctrl.updateConfig(cfg.copyWith(wifiOnly: v)),
                        proxyConfig: ctrl.proxyConfig,
                        onApplyProxy: ctrl.updateProxyConfig,
                        blockWebRtc: ctrl.blockWebRtc,
                        onBlockWebRtcChanged: ctrl.setBlockWebRtc,
                      ),
                    ),
                    const SizedBox(height: 16),
                    KeyedSubtree(
                      key: _sectionKeys[SettingsSectionId.system],
                      child: SystemSettingsSection(
                        themeMode: ctrl.themeMode,
                        onThemeModeChanged: ctrl.setThemeMode,
                        systemStatus: ctrl.systemStatus,
                        onOpenBatterySettings: () =>
                            _openBatterySettings(context),
                        appLockEnabled: ctrl.appLockEnabled,
                        onAppLockChanged: (value) =>
                            _toggleAppLock(context, value),
                      ),
                    ),
                    if (widget.updateController != null) ...[
                      const SizedBox(height: 16),
                      UpdateSettingsSection(
                        controller: widget.updateController!,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
