import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 下载页标题栏右侧操作组：清空当前列表 / 批量导入 / 新建任务。
class DownloadsHeaderActions extends StatelessWidget {
  const DownloadsHeaderActions({
    super.key,
    required this.hasCurrent,
    required this.onClear,
    required this.onBatchImport,
    required this.onNewTask,
  });

  final bool hasCurrent;
  final VoidCallback onClear;
  final VoidCallback onBatchImport;
  final VoidCallback onNewTask;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _HeaderActionButton(
          buttonKey: const Key('clearCurrentTasksBtn'),
          colors: colors,
          icon: AppIconKind.trash,
          label: '清空',
          enabled: hasCurrent,
          onPressed: onClear,
        ),
        const SizedBox(width: 8),
        _HeaderActionButton(
          buttonKey: const Key('openBatchImportBtn'),
          colors: colors,
          icon: AppIconKind.download,
          label: '批量',
          onPressed: onBatchImport,
        ),
        const SizedBox(width: 8),
        _HeaderActionButton(
          buttonKey: const Key('openNewTaskBtn'),
          colors: colors,
          icon: AppIconKind.plus,
          label: '新建',
          onPressed: onNewTask,
        ),
      ],
    );
  }
}

class _HeaderActionButton extends StatelessWidget {
  const _HeaderActionButton({
    required this.buttonKey,
    required this.colors,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.enabled = true,
  });

  final Key buttonKey;
  final AppColors colors;
  final AppIconKind icon;
  final String label;
  final VoidCallback onPressed;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final bg = colors.bgSecondary;
    final fg = enabled ? colors.textPrimary : colors.textMuted;
    return FilledButton.icon(
      key: buttonKey,
      onPressed: enabled ? onPressed : null,
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        side: BorderSide(color: colors.borderHairline),
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      icon: AppIcon(icon, size: 15, color: fg),
      label: Text(
        label,
        maxLines: 1,
        softWrap: false,
        style: AppTypography.metaSemiBold.copyWith(color: fg),
      ),
    );
  }
}
