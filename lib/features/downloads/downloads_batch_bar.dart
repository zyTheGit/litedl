import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 下载列表批量控制条：提供全部暂停 / 全部继续操作与按名称过滤。
class DownloadsBatchBar extends StatelessWidget {
  const DownloadsBatchBar({
    super.key,
    required this.showBatchActions,
    required this.hasRunning,
    required this.hasPaused,
    required this.onPauseAll,
    required this.onResumeAll,
  });

  final bool showBatchActions;
  final bool hasRunning;
  final bool hasPaused;
  final VoidCallback onPauseAll;
  final VoidCallback onResumeAll;

  @override
  Widget build(BuildContext context) {
    if (!showBatchActions) return const SizedBox.shrink();
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border(bottom: BorderSide(color: colors.borderHairline)),
      ),
      child: Row(
        children: [
          _ActionChipButton(
            key: const Key('pauseAllTasksBtn'),
            icon: AppIconKind.pause,
            label: '全部暂停',
            enabled: hasRunning,
            onTap: onPauseAll,
          ),
          const SizedBox(width: 8),
          _ActionChipButton(
            key: const Key('resumeAllTasksBtn'),
            icon: AppIconKind.play,
            label: '全部继续',
            enabled: hasPaused,
            onTap: onResumeAll,
          ),
        ],
      ),
    );
  }
}

class _ActionChipButton extends StatelessWidget {
  const _ActionChipButton({
    super.key,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final AppIconKind icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final fg = enabled ? colors.textPrimary : colors.textMuted;
    return SizedBox(
      height: 36,
      child: OutlinedButton.icon(
        onPressed: enabled ? onTap : null,
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.bgSecondary,
          side: BorderSide(color: colors.borderHairline),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        icon: AppIcon(icon, size: 14, color: fg),
        label: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: AppTypography.metaSemiBold.copyWith(color: fg),
        ),
      ),
    );
  }
}
