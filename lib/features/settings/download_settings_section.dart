import 'package:flutter/material.dart';

import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/settings/settings_group.dart';
import 'package:litedl/features/settings/thread_slider_row.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';
import 'package:litedl/shared/widgets/segmented_control.dart';

/// 设置页「下载」板块：线程数、并发任务数、全局限速、H.265 优先、默认格式与保存目录。
class DownloadSettingsSection extends StatefulWidget {
  const DownloadSettingsSection({
    super.key,
    required this.config,
    required this.onUpdateConfig,
    required this.onPickSaveDirectory,
    required this.onShowNotice,
  });

  final EngineConfig config;
  final ValueChanged<EngineConfig> onUpdateConfig;
  final VoidCallback onPickSaveDirectory;
  final ValueChanged<String> onShowNotice;

  @override
  State<DownloadSettingsSection> createState() =>
      _DownloadSettingsSectionState();
}

class _DownloadSettingsSectionState extends State<DownloadSettingsSection> {
  final _customSpeedCtrl = TextEditingController();

  @override
  void dispose() {
    _customSpeedCtrl.dispose();
    super.dispose();
  }

  void _applyCustomSpeed() {
    final kb = int.tryParse(_customSpeedCtrl.text.trim());
    if (kb == null || kb < 0) {
      widget.onShowNotice('请输入有效的非负整数');
      return;
    }
    widget.onUpdateConfig(widget.config.copyWith(maxBytesPerSec: kb * 1024));
    _customSpeedCtrl.clear();
    widget.onShowNotice(kb == 0 ? '已恢复不限速' : '已应用自定义限速 $kb KB/s');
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

  @override
  Widget build(BuildContext context) {
    final cfg = widget.config;
    final summary =
        '${cfg.maxThreads} 线程 · ${cfg.defaultFormat.name.toUpperCase()}';
    return SettingsPanel(
      key: const Key('settingsPanelDownload'),
      icon: AppIconKind.download,
      title: '下载',
      summary: summary,
      summaryKey: const Key('summaryDownload'),
      children: [
        ThreadSliderRow(
          threads: cfg.maxThreads,
          onChanged: (v) => widget.onUpdateConfig(cfg.copyWith(maxThreads: v)),
        ),
        _ConcurrentTasksRow(
          maxConcurrentTasks: cfg.maxConcurrentTasks,
          onChanged: (v) =>
              widget.onUpdateConfig(cfg.copyWith(maxConcurrentTasks: v)),
        ),
        _SpeedLimitRow(
          maxBytesPerSec: cfg.maxBytesPerSec,
          customSpeedCtrl: _customSpeedCtrl,
          onPresetSelected: (kbps) =>
              widget.onUpdateConfig(cfg.copyWith(maxBytesPerSec: kbps * 1024)),
          onApplyCustom: _applyCustomSpeed,
        ),
        SettingsSwitchRow(
          title: '优先选择 H.265 编码流',
          subtitle: '仅选流不转码，同分辨率默认优先 H.265',
          value: cfg.preferH265,
          onChanged: (v) => widget.onUpdateConfig(cfg.copyWith(preferH265: v)),
        ),
        SettingsSwitchRow(
          title: '下载完成时震动',
          subtitle: '任务成功导出后使用系统通知震动',
          value: cfg.completionVibration,
          onChanged: (v) => widget.onUpdateConfig(
            cfg.copyWith(completionVibration: v),
          ),
        ),
        SettingsSwitchRow(
          title: '下载完成时提示音',
          subtitle: '任务成功导出后播放系统通知音',
          value: cfg.completionSound,
          onChanged: (v) => widget.onUpdateConfig(
            cfg.copyWith(completionSound: v),
          ),
        ),
        _DefaultFormatRow(
          defaultFormat: cfg.defaultFormat,
          onChanged: (fmt) =>
              widget.onUpdateConfig(cfg.copyWith(defaultFormat: fmt)),
        ),
        _SaveDirectoryRow(
          label: _saveDirectoryLabel(cfg),
          stateText: _saveDirectoryState(cfg),
          onTap: widget.onPickSaveDirectory,
        ),
      ],
    );
  }
}

class _ConcurrentTasksRow extends StatelessWidget {
  const _ConcurrentTasksRow({
    required this.maxConcurrentTasks,
    required this.onChanged,
  });

  final int maxConcurrentTasks;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '最大同时下载任务数',
            style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            '并发任务队列上限（支持拖拽与置顶抢占）',
            style: AppTypography.meta.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: 10),
          SegmentedControl<int>(
            value: maxConcurrentTasks,
            onChanged: onChanged,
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
    );
  }
}

class _SpeedLimitRow extends StatelessWidget {
  const _SpeedLimitRow({
    required this.maxBytesPerSec,
    required this.customSpeedCtrl,
    required this.onPresetSelected,
    required this.onApplyCustom,
  });

  final int maxBytesPerSec;
  final TextEditingController customSpeedCtrl;
  final ValueChanged<int> onPresetSelected;
  final VoidCallback onApplyCustom;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final speedPreset = switch (maxBytesPerSec) {
      0 => 0,
      const (500 * 1024) => 500,
      const (2 * 1024 * 1024) => 2048,
      const (5 * 1024 * 1024) => 5120,
      _ => -1,
    };

    return Padding(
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
                      style: AppTypography.meta.copyWith(color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              Text(
                formatSpeedLimitLabel(maxBytesPerSec),
                key: const Key('speedLimitLabel'),
                style: AppTypography.tabular(
                  AppTypography.metaSemiBold.copyWith(color: colors.accent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SegmentedControl<int>(
            value: speedPreset,
            onChanged: onPresetSelected,
            options: const [
              SegmentOption(value: 0, label: '不限速'),
              SegmentOption(value: 500, label: '500K'),
              SegmentOption(value: 2048, label: '2M'),
              SegmentOption(value: 5120, label: '5M'),
            ],
          ),
          const SizedBox(height: 10),
          _CustomSpeedInputRow(
            controller: customSpeedCtrl,
            onApply: onApplyCustom,
          ),
        ],
      ),
    );
  }
}

class _CustomSpeedInputRow extends StatelessWidget {
  const _CustomSpeedInputRow({
    required this.controller,
    required this.onApply,
  });

  final TextEditingController controller;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('customSpeedInput'),
            controller: controller,
            keyboardType: TextInputType.number,
            style: AppTypography.tabular(
              AppTypography.body.copyWith(color: colors.textPrimary),
            ),
            decoration: InputDecoration(
              hintText: '输入自定义限速 KB/s，0 为不限速',
              hintStyle: AppTypography.meta.copyWith(color: colors.textMuted),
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
            onPressed: onApply,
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
    );
  }
}

class _DefaultFormatRow extends StatelessWidget {
  const _DefaultFormatRow({
    required this.defaultFormat,
    required this.onChanged,
  });

  final TargetFormat defaultFormat;
  final ValueChanged<TargetFormat> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '默认输出格式（单选）',
            style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            '每个任务只输出 1 份所选格式文件',
            style: AppTypography.meta.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: 10),
          SegmentedControl<TargetFormat>(
            value: defaultFormat,
            onChanged: onChanged,
            options: const [
              SegmentOption(value: TargetFormat.mp4, label: 'MP4（推荐）'),
              SegmentOption(value: TargetFormat.mkv, label: 'MKV'),
              SegmentOption(value: TargetFormat.ts, label: 'TS'),
            ],
          ),
        ],
      ),
    );
  }
}

class _SaveDirectoryRow extends StatelessWidget {
  const _SaveDirectoryRow({
    required this.label,
    required this.stateText,
    required this.onTap,
  });

  final String label;
  final String stateText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '默认保存目录',
                    style: AppTypography.bodyMedium
                        .copyWith(color: colors.textPrimary),
                  ),
                  Text(
                    label,
                    style: AppTypography.meta.copyWith(color: colors.textMuted),
                  ),
                ],
              ),
            ),
            Text(
              stateText,
              style: AppTypography.metaSemiBold.copyWith(color: colors.accent),
            ),
          ],
        ),
      ),
    );
  }
}
