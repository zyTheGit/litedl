import 'package:flutter/material.dart';
import 'package:litedl/core/models/update_manifest.dart';
import 'package:litedl/features/settings/settings_group.dart';
import 'package:litedl/features/settings/update_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 设置页「版本与更新」板块：当前版本、手动检查、升级入口与自动检查开关。
class UpdateSettingsSection extends StatelessWidget {
  const UpdateSettingsSection({super.key, required this.controller});

  final UpdateController controller;

  Future<void> _manualCheck(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await controller.checkForUpdate(manual: true);
    if (!context.mounted) return;
    if (!ok) {
      messenger?.showSnackBar(
        SnackBar(content: Text(controller.errorMessage ?? '检查更新失败，请稍后重试')),
      );
    } else if (controller.phase == UpdatePhase.upToDate) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('当前已是最新版本')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final version = controller.currentVersion;
        final phase = controller.phase;
        final busy =
            phase == UpdatePhase.checking || phase == UpdatePhase.downloading;
        final manifest = controller.manifest;
        final showUpdateRow = manifest != null &&
            phase != UpdatePhase.idle &&
            phase != UpdatePhase.upToDate &&
            phase != UpdatePhase.checking;
        final versionLabel = version.versionName.isEmpty
            ? '未知'
            : 'v${version.versionName} (${version.versionCode})';
        return SettingsPanel(
          key: const Key('settingsPanelUpdate'),
          icon: AppIconKind.info,
          title: '版本与更新',
          summary: controller.panelSummary,
          summaryKey: const Key('summaryUpdate'),
          children: [
            _CurrentVersionRow(
              versionLabel: versionLabel,
              busy: busy,
              onCheck: () => _manualCheck(context),
            ),
            if (showUpdateRow)
              _UpdateActionRow(controller: controller, manifest: manifest),
            SettingsSwitchRow(
              title: '自动检查更新',
              subtitle: '启动与回到前台时检查，发现新版本发送通知提醒',
              value: controller.autoCheck,
              onChanged: (v) => controller.setAutoCheck(v),
            ),
          ],
        );
      },
    );
  }
}

class _CurrentVersionRow extends StatelessWidget {
  const _CurrentVersionRow({
    required this.versionLabel,
    required this.busy,
    required this.onCheck,
  });

  final String versionLabel;
  final bool busy;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '当前版本',
                  style:
                      AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
                ),
                Text(
                  busy ? '正在检查更新…' : versionLabel,
                  key: const Key('updateCurrentVersion'),
                  style: AppTypography.meta.copyWith(color: colors.textMuted),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: OutlinedButton(
              key: const Key('updateCheckBtn'),
              onPressed: busy ? null : onCheck,
              style: OutlinedButton.styleFrom(
                backgroundColor: colors.bgSecondary,
                side: BorderSide(color: colors.borderHairline),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(10)),
                ),
              ),
              child: Text(
                busy ? '检查中…' : '检查更新',
                maxLines: 1,
                softWrap: false,
                style: AppTypography.metaSemiBold
                    .copyWith(color: colors.textPrimary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UpdateActionRow extends StatelessWidget {
  const _UpdateActionRow({required this.controller, required this.manifest});

  final UpdateController controller;
  final UpdateManifest manifest;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final phase = controller.phase;
    if (phase == UpdatePhase.downloading) {
      return _DownloadingRow(controller: controller, manifest: manifest);
    }
    final String title;
    final String subtitle;
    final String actionLabel;
    VoidCallback? action;
    switch (phase) {
      case UpdatePhase.readyToInstall:
        title = '安装包已就绪';
        subtitle = controller.errorMessage ?? '点击安装并按系统提示确认升级';
        actionLabel = '安装';
        action = () => controller.install();
      case UpdatePhase.failed:
        title = '更新失败';
        subtitle = controller.errorMessage ?? '请重试';
        actionLabel = '重试';
        action = () => controller.retry();
      default:
        title = '发现新版本 v${manifest.versionName}';
        subtitle = controller.isSkipped ? '已忽略此版本，仍可手动升级' : manifest.notificationText;
        actionLabel = '升级';
        action = () => controller.startDownload();
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.bodyMedium
                      .copyWith(color: colors.textPrimary),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.meta.copyWith(
                    color: phase == UpdatePhase.failed
                        ? colors.statusError
                        : colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          _SectionActionButton(
            key: const Key('updateActionBtn'),
            label: actionLabel,
            primary: phase == UpdatePhase.readyToInstall,
            onTap: action,
          ),
        ],
      ),
    );
  }
}

class _DownloadingRow extends StatelessWidget {
  const _DownloadingRow({required this.controller, required this.manifest});

  final UpdateController controller;
  final UpdateManifest manifest;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final progress = controller.downloadProgress;
    final percent = progress == null ? null : (progress * 100).round();
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '正在下载 v${manifest.versionName}',
                  style: AppTypography.bodyMedium
                      .copyWith(color: colors.textPrimary),
                ),
              ),
              Text(
                percent == null
                    ? formatBytes(controller.downloadedBytes)
                    : '$percent%',
                key: const Key('updateSectionProgress'),
                style: AppTypography.tabular(
                  AppTypography.metaSemiBold.copyWith(color: colors.accent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              color: colors.statusDownloading,
              backgroundColor: colors.bgSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionActionButton extends StatelessWidget {
  const _SectionActionButton({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = Text(
      label,
      maxLines: 1,
      softWrap: false,
      style: AppTypography.metaSemiBold
          .copyWith(color: primary ? colors.onAccent : colors.textPrimary),
    );
    if (primary) {
      return SizedBox(
        height: 44,
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: colors.accent,
            foregroundColor: colors.onAccent,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(10)),
            ),
          ),
          child: text,
        ),
      );
    }
    return SizedBox(
      height: 44,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.bgSecondary,
          side: BorderSide(color: colors.borderHairline),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
          ),
        ),
        child: text,
      ),
    );
  }
}
