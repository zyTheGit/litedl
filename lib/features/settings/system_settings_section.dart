import 'package:flutter/material.dart';

import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/settings/settings_group.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';
import 'package:litedl/shared/widgets/app_toggle.dart';
import 'package:litedl/shared/widgets/segmented_control.dart';

/// 设置页「系统」板块：界面外观主题、常驻进度通知权限、忽略系统电池优化与应用锁。
class SystemSettingsSection extends StatelessWidget {
  const SystemSettingsSection({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.systemStatus,
    required this.onOpenBatterySettings,
    required this.appLockEnabled,
    required this.onAppLockChanged,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final SystemStatus systemStatus;
  final VoidCallback onOpenBatterySettings;
  final bool appLockEnabled;
  final Future<void> Function(bool enabled) onAppLockChanged;

  String get _themeSummary => switch (themeMode) {
        ThemeMode.system => '跟随系统',
        ThemeMode.light => '浅色',
        ThemeMode.dark => '深色',
      };

  @override
  Widget build(BuildContext context) {
    return SettingsPanel(
      key: const Key('settingsPanelSystem'),
      icon: AppIconKind.settings,
      title: '系统',
      summary: _themeSummary,
      summaryKey: const Key('summarySystem'),
      children: [
        _ThemeModeRow(
          themeMode: themeMode,
          onChanged: onThemeModeChanged,
        ),
        _NotificationStatusRow(granted: systemStatus.notificationsGranted),
        _BatteryOptimizationRow(
          ignored: systemStatus.batteryOptimizationIgnored,
          onTap: onOpenBatterySettings,
        ),
        _AppLockRow(
          enabled: appLockEnabled,
          onChanged: onAppLockChanged,
        ),
      ],
    );
  }
}

class _ThemeModeRow extends StatelessWidget {
  const _ThemeModeRow({
    required this.themeMode,
    required this.onChanged,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '界面外观主题',
            style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: 10),
          SegmentedControl<ThemeMode>(
            value: themeMode,
            onChanged: onChanged,
            options: const [
              SegmentOption(value: ThemeMode.system, label: '跟随系统'),
              SegmentOption(value: ThemeMode.light, label: '浅色'),
              SegmentOption(value: ThemeMode.dark, label: '深色'),
            ],
          ),
        ],
      ),
    );
  }
}

class _NotificationStatusRow extends StatelessWidget {
  const _NotificationStatusRow({required this.granted});

  final bool granted;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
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
                  style: AppTypography.meta.copyWith(color: colors.textMuted),
                ),
              ],
            ),
          ),
          Text(
            granted ? '已开启' : '未开启',
            style: AppTypography.metaSemiBold.copyWith(
              color: granted ? colors.statusCompleted : colors.statusPaused,
            ),
          ),
        ],
      ),
    );
  }
}

class _AppLockRow extends StatelessWidget {
  const _AppLockRow({
    required this.enabled,
    required this.onChanged,
  });

  final bool enabled;
  final Future<void> Function(bool enabled) onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '应用锁',
                  style: AppTypography.bodyMedium
                      .copyWith(color: colors.textPrimary),
                ),
                Text(
                  '打开应用或返回前台时验证指纹 / 锁屏密码',
                  style: AppTypography.meta.copyWith(color: colors.textMuted),
                ),
              ],
            ),
          ),
          AppToggle(
            value: enabled,
            semanticLabel: '应用锁',
            onChanged: (next) => onChanged(next),
          ),
        ],
      ),
    );
  }
}

class _BatteryOptimizationRow extends StatelessWidget {
  const _BatteryOptimizationRow({
    required this.ignored,
    required this.onTap,
  });

  final bool ignored;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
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
                  style: AppTypography.meta.copyWith(color: colors.textMuted),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                backgroundColor: colors.bgSecondary,
                side: BorderSide(color: colors.borderHairline),
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(10)),
                ),
              ),
              child: Text(
                ignored ? '已忽略' : '去设置',
                maxLines: 1,
                softWrap: false,
                style: AppTypography.metaSemiBold.copyWith(
                  color: ignored ? colors.statusCompleted : colors.statusPaused,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
