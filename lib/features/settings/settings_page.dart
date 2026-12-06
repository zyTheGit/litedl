import 'package:flutter/material.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/browser/browser_cache_cleaner.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/settings/browser_settings_section.dart';
import 'package:litedl/features/settings/filter_rule_section.dart';
import 'package:litedl/features/settings/proxy_settings_section.dart';
import 'package:litedl/features/settings/settings_group.dart';
import 'package:litedl/features/settings/storage_maintenance_section.dart';
import 'package:litedl/features/settings/thread_slider_row.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/segmented_control.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});

  final DownloadsController controller;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.controller.refreshSystemStatus();
    }
  }

  /// 打开 SAF 目录选择器，选中后持久化并提示。
  Future<void> _pickSaveDirectory(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final uri = await widget.controller.pickSaveDirectory();
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text(uri == null ? '已取消选择保存目录' : '已切换自定义保存目录')),
    );
  }

  String _saveDirectoryLabel(EngineConfig cfg) {
    final raw = cfg.saveDirUri;
    if (raw == null || raw.isEmpty) return 'Download/LiteDL/';
    final segments = Uri.tryParse(raw)?.pathSegments ?? const <String>[];
    return segments.isEmpty ? '自定义目录' : '${segments.last}/';
  }

  String _saveDirectoryState(EngineConfig cfg) {
    final raw = cfg.saveDirUri;
    return (raw == null || raw.isEmpty) ? '系统下载目录' : '已自定义';
  }

  final _customSpeedCtrl = TextEditingController();
  final _blacklistCtrl = TextEditingController();
  final _whitelistCtrl = TextEditingController();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _customSpeedCtrl.dispose();
    _blacklistCtrl.dispose();
    _whitelistCtrl.dispose();
    super.dispose();
  }

  void _showNotice(BuildContext context, String msg) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _openBatterySettings(BuildContext context) async {
    try {
      await widget.controller.openBatteryOptimizationSettings();
    } catch (_) {
      if (!context.mounted) return;
      _showNotice(context, '无法打开系统电池设置，请在系统应用信息中手动调整');
    }
  }

  void _applyCustomSpeed() {
    final kb = int.tryParse(_customSpeedCtrl.text.trim());
    if (kb == null || kb < 0) {
      _showNotice(context, '请输入有效的非负整数');
      return;
    }
    widget.controller.updateConfig(
      widget.controller.config.copyWith(maxBytesPerSec: kb * 1024),
    );
    _customSpeedCtrl.clear();
    _showNotice(context, kb == 0 ? '已恢复不限速' : '已应用自定义限速 $kb KB/s');
  }
  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final cfg = widget.controller.config;
        final sys = widget.controller.systemStatus;
        final speedPreset = switch (cfg.maxBytesPerSec) {
          0 => 0,
          const (500 * 1024) => 500,
          const (2 * 1024 * 1024) => 2048,
          const (5 * 1024 * 1024) => 5120,
          _ => -1,
        };

        return Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: BoxDecoration(
                color: colors.bgSurface,
                border: Border(bottom: BorderSide(color: colors.borderHairline)),
              ),
              child: Text(
                '设置',
                style: AppTypography.title.copyWith(color: colors.textPrimary),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 32),
                children: [
                  const SettingsGroupLabel('下载性能与网络'),
                  SettingsGroupSurface(
                    children: [
                      ThreadSliderRow(
                        threads: cfg.maxThreads,
                        onChanged: (v) => widget.controller.updateConfig(
                          cfg.copyWith(maxThreads: v),
                        ),
                      ),
                      Divider(height: 1, color: colors.borderHairline),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '最大同时下载任务数',
                              style: AppTypography.bodyMedium
                                  .copyWith(color: colors.textPrimary),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '并发任务队列上限（支持拖拽与置顶抢占）',
                              style: AppTypography.meta.copyWith(color: colors.textMuted),
                            ),
                            const SizedBox(height: 10),
                            SegmentedControl<int>(
                              value: cfg.maxConcurrentTasks,
                              onChanged: (v) => widget.controller.updateConfig(
                                cfg.copyWith(maxConcurrentTasks: v),
                              ),
                              options: const [
                                SegmentOption(value: 1, label: '1'),
                                SegmentOption(value: 2, label: '2'),
                                SegmentOption(value: 3, label: '3'),
                                SegmentOption(value: 4, label: '4'),
                                SegmentOption(value: 5, label: '5'),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: colors.borderHairline),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '全局最大下载速率',
                                        style: AppTypography.bodyMedium
                                            .copyWith(color: colors.textPrimary),
                                      ),
                                      Text(
                                        '所有线程共享带宽上限，修改后实时生效',
                                        style: AppTypography.meta
                                            .copyWith(color: colors.textMuted),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  formatSpeedLimitLabel(cfg.maxBytesPerSec),
                                  key: const Key('speedLimitLabel'),
                                  style: AppTypography.tabular(
                                    AppTypography.metaSemiBold
                                        .copyWith(color: colors.accent),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            SegmentedControl<int>(
                              value: speedPreset,
                              onChanged: (kbps) => widget.controller.updateConfig(
                                cfg.copyWith(maxBytesPerSec: kbps * 1024),
                              ),
                              options: const [
                                SegmentOption(value: 0, label: '不限速'),
                                SegmentOption(value: 500, label: '500K'),
                                SegmentOption(value: 2048, label: '2M'),
                                SegmentOption(value: 5120, label: '5M'),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    key: const Key('customSpeedInput'),
                                    controller: _customSpeedCtrl,
                                    keyboardType: TextInputType.number,
                                    style: AppTypography.tabular(
                                      AppTypography.body.copyWith(color: colors.textPrimary),
                                    ),
                                    decoration: InputDecoration(
                                      hintText: '输入自定义限速 KB/s，0 为不限速',
                                      hintStyle: AppTypography.meta
                                          .copyWith(color: colors.textMuted),
                                      filled: true,
                                      fillColor: colors.bgSecondary,
                                      isDense: true,
                                      contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 11,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        borderSide: BorderSide(color: colors.borderHairline),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        borderSide: BorderSide(color: colors.borderHairline),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        borderSide: BorderSide(color: colors.accent),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  height: 44,
                                  child: OutlinedButton(
                                    key: const Key('applyCustomSpeedBtn'),
                                    onPressed: _applyCustomSpeed,
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: colors.bgSecondary,
                                      side: BorderSide(color: colors.borderHairline),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    child: Text(
                                      '应用',
                                      maxLines: 1,
                                      softWrap: false,
                                      style: AppTypography.metaSemiBold
                                          .copyWith(color: colors.textPrimary),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: colors.borderHairline),
                      SettingsSwitchRow(
                        title: '仅在 Wi-Fi 下下载',
                        subtitle: '移动网络时自动暂停排队',
                        value: cfg.wifiOnly,
                        onChanged: (v) => widget.controller.updateConfig(
                          cfg.copyWith(wifiOnly: v),
                        ),
                      ),
                    ],
                  ),
                  const SettingsGroupLabel('编码与输出格式'),
                  SettingsGroupSurface(
                    children: [
                      SettingsSwitchRow(
                        title: '优先选择 H.265 编码流',
                        subtitle: '仅选流不转码，同分辨率默认优先 H.265',
                        value: cfg.preferH265,
                        onChanged: (v) => widget.controller.updateConfig(
                          cfg.copyWith(preferH265: v),
                        ),
                      ),
                      Divider(height: 1, color: colors.borderHairline),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '默认输出格式（单选）',
                              style: AppTypography.bodyMedium
                                  .copyWith(color: colors.textPrimary),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '每个任务只输出 1 份所选格式文件',
                              style: AppTypography.meta.copyWith(color: colors.textMuted),
                            ),
                            const SizedBox(height: 10),
                            SegmentedControl<TargetFormat>(
                              value: cfg.defaultFormat,
                              onChanged: (fmt) => widget.controller.updateConfig(
                                cfg.copyWith(defaultFormat: fmt),
                              ),
                              options: const [
                                SegmentOption(value: TargetFormat.mp4, label: 'MP4（推荐）'),
                                SegmentOption(value: TargetFormat.mkv, label: 'MKV'),
                                SegmentOption(value: TargetFormat.ts, label: 'TS'),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SettingsGroupLabel('嗅探关键字过滤规则'),
                  SettingsGroupSurface(
                    children: [
                      FilterRuleSection(
                        title: '排除关键字（黑名单）',
                        hintText: '添加排除词，例如 ad 或 preview',
                        emptyHint: '暂无排除规则，命中即屏蔽',
                        rules: widget.controller.blacklist,
                        inputController: _blacklistCtrl,
                        onAdd: (kw) {
                          widget.controller.addFilterRule(isBlacklist: true, keyword: kw);
                          _blacklistCtrl.clear();
                        },
                        onToggle: (id) => widget.controller
                            .toggleFilterRule(isBlacklist: true, id: id),
                        onDelete: (id) => widget.controller
                            .removeFilterRule(isBlacklist: true, id: id),
                      ),
                      Divider(height: 1, color: colors.borderHairline),
                      FilterRuleSection(
                        title: '包含关键字（白名单）',
                        hintText: '添加包含词，例如 1080 或 master',
                        emptyHint: '暂无包含规则，添加后仅展示命中资源',
                        rules: widget.controller.whitelist,
                        inputController: _whitelistCtrl,
                        onAdd: (kw) {
                          widget.controller.addFilterRule(isBlacklist: false, keyword: kw);
                          _whitelistCtrl.clear();
                        },
                        onToggle: (id) => widget.controller
                            .toggleFilterRule(isBlacklist: false, id: id),
                        onDelete: (id) => widget.controller
                            .removeFilterRule(isBlacklist: false, id: id),
                      ),
                    ],
                  ),
                  BrowserSettingsSection(
                    confirmCrossSiteNavigation: widget.controller.confirmCrossSiteNavigation,
                    onConfirmChanged: widget.controller.setConfirmCrossSiteNavigation,
                    blockWebRtc: widget.controller.blockWebRtc,
                    onBlockWebRtcChanged: widget.controller.setBlockWebRtc,
                  ),
                  ProxySettingsSection(
                    proxyConfig: widget.controller.proxyConfig,
                    onApply: widget.controller.updateProxyConfig,
                  ),
                  StorageMaintenanceSection(
                    historyCount: widget.controller.browserHistory.length,
                    onClear: () async {
                      await clearBrowserCache();
                      await widget.controller.clearBrowserHistory();
                    },
                    onClearCookies: clearBrowserCookiesAndSiteData,
                  ),
                  const SettingsGroupLabel('存储、保活与主题'),
                  SettingsGroupSurface(
                    children: [
                      InkWell(
                        onTap: () => _pickSaveDirectory(context),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('默认保存目录', style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary)),
                                    Text(_saveDirectoryLabel(cfg), style: AppTypography.meta.copyWith(color: colors.textMuted)),
                                  ],
                                ),
                              ),
                              Text(
                                _saveDirectoryState(cfg),
                                style: AppTypography.metaSemiBold
                                    .copyWith(color: colors.accent),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Divider(height: 1, color: colors.borderHairline),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '常驻进度通知权限',
                                    style: AppTypography.bodyMedium
                                        .copyWith(color: colors.textPrimary),
                                  ),
                                  Text(
                                    'Android 后台服务进度与暂停控制',
                                    style: AppTypography.meta
                                        .copyWith(color: colors.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              sys.notificationsGranted ? '已开启' : '未开启',
                              style: AppTypography.metaSemiBold.copyWith(
                                color: sys.notificationsGranted
                                    ? colors.statusCompleted
                                    : colors.statusPaused,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: colors.borderHairline),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '忽略系统电池优化',
                                    style: AppTypography.bodyMedium
                                        .copyWith(color: colors.textPrimary),
                                  ),
                                  Text(
                                    '防止息屏锁屏后下载进程被休眠',
                                    style: AppTypography.meta
                                        .copyWith(color: colors.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(
                              height: 44,
                              child: OutlinedButton(
                                onPressed: () => _openBatterySettings(context),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: colors.bgSecondary,
                                  side: BorderSide(color: colors.borderHairline),
                                  shape: const RoundedRectangleBorder(
                                    borderRadius: BorderRadius.all(Radius.circular(10)),
                                  ),
                                ),
                                child: Text(
                                  sys.batteryOptimizationIgnored ? '已忽略' : '去设置',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: AppTypography.metaSemiBold.copyWith(
                                    color: sys.batteryOptimizationIgnored
                                        ? colors.statusCompleted
                                        : colors.statusPaused,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: colors.borderHairline),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '界面外观主题',
                              style: AppTypography.bodyMedium
                                  .copyWith(color: colors.textPrimary),
                            ),
                            const SizedBox(height: 10),
                            SegmentedControl<ThemeMode>(
                              value: widget.controller.themeMode,
                              onChanged: widget.controller.setThemeMode,
                              options: const [
                                SegmentOption(value: ThemeMode.system, label: '跟随系统'),
                                SegmentOption(value: ThemeMode.light, label: '浅色'),
                                SegmentOption(value: ThemeMode.dark, label: '深色'),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
