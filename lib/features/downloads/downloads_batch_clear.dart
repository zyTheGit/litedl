import 'package:flutter/material.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 下载列表「批量清空」的二次确认弹窗；true 表示用户确认。
Future<bool> showBatchClearConfirmDialog(
  BuildContext context, {
  required String tabLabel,
  required int count,
}) async {
  final colors = context.appColors;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: colors.bgSurface,
      title: Text(
        '批量清空当前列表？',
        style: AppTypography.title.copyWith(color: colors.textPrimary),
      ),
      content: Text(
        '将移除「$tabLabel」中的 $count 个任务记录，不会删除已下载的文件。',
        style: AppTypography.body.copyWith(color: colors.textMuted),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      actions: [
        SizedBox(
          height: 44,
          child: TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消', maxLines: 1, softWrap: false),
          ),
        ),
        SizedBox(
          height: 44,
          child: FilledButton(
            key: const Key('clearCurrentTasksConfirmBtn'),
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              foregroundColor: colors.onAccent,
            ),
            child: const Text('清空', maxLines: 1, softWrap: false),
          ),
        ),
      ],
    ),
  );
  return confirmed == true;
}

/// 清空当前分段任务：只删任务记录，不触碰已下载文件。
Future<void> clearCurrentTasks({
  required BuildContext context,
  required DownloadsController controller,
  required List<DownloadTask> tasks,
  required bool isActiveTab,
  required VoidCallback onDone,
}) async {
  if (tasks.isEmpty) return;
  final confirmed = await showBatchClearConfirmDialog(
    context,
    tabLabel: isActiveTab ? '下载中' : '已完成',
    count: tasks.length,
  );
  if (!confirmed || !context.mounted) return;
  await controller.deleteTasks(tasks.map((t) => t.id).toList());
  if (!context.mounted) return;
  onDone();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('已清空 ${tasks.length} 个任务')),
  );
}
