import 'package:flutter/material.dart';

import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:litedl/features/settings/filter_rule_section.dart';
import 'package:litedl/features/settings/search_engine_row.dart';
import 'package:litedl/features/settings/settings_group.dart';
import 'package:litedl/features/settings/storage_maintenance_section.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 设置页「嗅探」板块：黑/白名单规则、跨站跳转二次确认与浏览数据清理。
class SniffSettingsSection extends StatefulWidget {
  const SniffSettingsSection({
    super.key,
    required this.blacklist,
    required this.whitelist,
    required this.onAddRule,
    required this.onToggleRule,
    required this.onRemoveRule,
    required this.confirmCrossSiteNavigation,
    required this.onConfirmChanged,
    required this.historyCount,
    required this.loadCacheBytes,
    required this.onClearBrowserData,
    this.onClearCookies,
    this.cacheRefreshToken = 0,
    this.confirmExitCleanup = true,
    this.onConfirmExitCleanupChanged,
    this.clipboardLinkDetection = true,
    this.onClipboardLinkDetectionChanged,
    this.searchEngine = const SearchEngineConfig(),
    this.onSearchEngineChanged,
    this.onExportRules,
    this.onImportRules,
    this.onLoadAdPreset,
  });

  final List<FilterRule> blacklist;
  final List<FilterRule> whitelist;
  final void Function(bool isBlacklist, String keyword) onAddRule;
  final void Function(bool isBlacklist, String id) onToggleRule;
  final void Function(bool isBlacklist, String id) onRemoveRule;
  final bool confirmCrossSiteNavigation;
  final ValueChanged<bool> onConfirmChanged;
  final int historyCount;
  final Future<int> Function() loadCacheBytes;
  final Future<void> Function() onClearBrowserData;
  final Future<void> Function()? onClearCookies;
  final int cacheRefreshToken;
  final bool confirmExitCleanup;
  final ValueChanged<bool>? onConfirmExitCleanupChanged;
  final bool clipboardLinkDetection;
  final ValueChanged<bool>? onClipboardLinkDetectionChanged;
  final SearchEngineConfig searchEngine;
  final ValueChanged<SearchEngineConfig>? onSearchEngineChanged;
  final Future<void> Function()? onExportRules;
  final Future<void> Function()? onImportRules;
  final Future<void> Function()? onLoadAdPreset;

  @override
  State<SniffSettingsSection> createState() => _SniffSettingsSectionState();
}

class _SniffSettingsSectionState extends State<SniffSettingsSection> {
  final _blacklistCtrl = TextEditingController();
  final _whitelistCtrl = TextEditingController();

  @override
  void dispose() {
    _blacklistCtrl.dispose();
    _whitelistCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabledCount =
        widget.blacklist.where((r) => r.enabled).length +
            widget.whitelist.where((r) => r.enabled).length;
    final summary = enabledCount > 0 ? '已启用 $enabledCount 条规则' : '暂无规则';

    return SettingsPanel(
      key: const Key('settingsPanelSniff'),
      icon: AppIconKind.globe,
      title: '嗅探',
      summary: summary,
      summaryKey: const Key('summarySniff'),
      children: [
        FilterRuleSection(
          title: '排除关键字（黑名单）',
          hintText: '添加排除词，例如 ad 或 preview',
          emptyHint: '暂无排除规则，命中即屏蔽',
          rules: widget.blacklist,
          inputController: _blacklistCtrl,
          onAdd: (kw) {
            widget.onAddRule(true, kw);
            _blacklistCtrl.clear();
          },
          onToggle: (id) => widget.onToggleRule(true, id),
          onDelete: (id) => widget.onRemoveRule(true, id),
        ),
        FilterRuleSection(
          title: '包含关键字（白名单）',
          hintText: '添加包含词，例如 1080 或 master',
          emptyHint: '暂无包含规则，添加后仅展示命中资源',
          rules: widget.whitelist,
          inputController: _whitelistCtrl,
          onAdd: (kw) {
            widget.onAddRule(false, kw);
            _whitelistCtrl.clear();
          },
          onToggle: (id) => widget.onToggleRule(false, id),
          onDelete: (id) => widget.onRemoveRule(false, id),
        ),
        if (widget.onExportRules != null &&
            widget.onImportRules != null &&
            widget.onLoadAdPreset != null)
          _FilterRuleActions(
            onExport: widget.onExportRules!,
            onImport: widget.onImportRules!,
            onPreset: widget.onLoadAdPreset!,
          ),
        SettingsSwitchRow(
          title: '跨站跳转二次确认',
          subtitle: '跳转域名与当前页面不一致时先询问；关闭后直接跳转',
          value: widget.confirmCrossSiteNavigation,
          onChanged: widget.onConfirmChanged,
        ),
        if (widget.onSearchEngineChanged != null)
          SearchEngineRow(
            config: widget.searchEngine,
            onChanged: widget.onSearchEngineChanged!,
          ),
        if (widget.onConfirmExitCleanupChanged != null)
          SettingsSwitchRow(
            key: const Key('confirmExitCleanupRow'),
            title: '退出前提示清理浏览数据',
            subtitle: '退出应用前存在浏览记录或网页缓存时弹窗提醒',
            value: widget.confirmExitCleanup,
            onChanged: widget.onConfirmExitCleanupChanged!,
          ),
        if (widget.onClipboardLinkDetectionChanged != null)
          SettingsSwitchRow(
            key: const Key('clipboardLinkDetectionRow'),
            title: '识别剪贴板视频链接',
            subtitle: '回到前台时检查 .m3u8 / .mp4 / .mkv；应用锁开启时停用',
            value: widget.clipboardLinkDetection,
            onChanged: widget.onClipboardLinkDetectionChanged!,
          ),
        StorageMaintenanceSection(
          historyCount: widget.historyCount,
          loadCacheBytes: widget.loadCacheBytes,
          refreshToken: widget.cacheRefreshToken,
          onClear: widget.onClearBrowserData,
          onClearCookies: widget.onClearCookies,
        ),
      ],
    );
  }
}

class _FilterRuleActions extends StatelessWidget {
  const _FilterRuleActions({
    required this.onExport,
    required this.onImport,
    required this.onPreset,
  });

  final Future<void> Function() onExport;
  final Future<void> Function() onImport;
  final Future<void> Function() onPreset;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _actionButton('导出 JSON', onExport, colors),
          _actionButton('导入 JSON', onImport, colors),
          _actionButton('广告屏蔽预设', onPreset, colors),
        ],
      ),
    );
  }

  Widget _actionButton(
    String label,
    Future<void> Function() onPressed,
    AppColors colors,
  ) =>
      SizedBox(
        height: 44,
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.textPrimary,
            side: BorderSide(color: colors.borderHairline),
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          child: Text(label, maxLines: 1, softWrap: false),
        ),
      );
}
