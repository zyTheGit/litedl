import 'package:flutter/material.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/downloads/failure_detail_sheet.dart';
import 'package:litedl/features/downloads/task_sheet.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 任务「更多操作」面板。
///
/// 从 `downloads_page.dart` 抽出：该文件已超过 400 行，按仓库棘轮规则
/// 新增功能只进新文件。行为与原实现一致，仅追加「查看失败详情」。
Future<void> showTaskActionSheet(
  BuildContext context,
  DownloadsController controller,
  DownloadTask task,
) async {
  final colors = context.appColors;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: colors.scrim,
    builder: (sheetCtx) {
      return Container(
        decoration: BoxDecoration(
          color: colors.bgSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          border: Border(top: BorderSide(color: colors.borderHairline)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        task.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodySemiBold.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.borderHairline),
              if (task.status == TaskStatus.failed)
                ActionSheetTile(
                  key: const Key('sheetShowFailureDetail'),
                  label: '查看失败详情',
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    showFailureDetailSheet(
                      context,
                      task: task,
                      controller: controller,
                    );
                  },
                ),
              if (task.status.isActiveTab &&
                  task.status != TaskStatus.downloading)
                ActionSheetTile(
                  label: '置顶优先下载',
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    await controller.prioritizeTask(task.id);
                  },
                ),
              if (task.canSwitchQuality)
                ActionSheetTile(
                  label: '切换画质 (${task.qualityLabel})',
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    showSwitchQualitySheet(context, controller, task);
                  },
                ),
              ActionSheetTile(
                label: '重命名',
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  showRenameTaskDialog(context, controller, task);
                },
              ),
              if (task.status == TaskStatus.completed &&
                  task.outputPath != null &&
                  task.outputPath!.isNotEmpty) ...[
                ActionSheetTile(
                  label: '外部播放器打开',
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    await controller.openExternalPlayer(task.outputPath!);
                  },
                ),
                ActionSheetTile(
                  label: '分享文件',
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    await controller.shareFile(task.outputPath!);
                  },
                ),
              ],
              ActionSheetTile(
                label: '删除任务',
                isDanger: true,
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  showDeleteTaskDialog(context, controller, task);
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showRenameTaskDialog(
  BuildContext context,
  DownloadsController controller,
  DownloadTask task,
) async {
  final textCtrl = TextEditingController(text: task.name);
  final colors = context.appColors;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: colors.bgSurface,
      title: Text(
        '重命名任务',
        style: AppTypography.title.copyWith(color: colors.textPrimary),
      ),
      content: TextField(
        controller: textCtrl,
        autofocus: true,
        style: AppTypography.body.copyWith(color: colors.textPrimary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(
            '取消',
            style: AppTypography.bodyMedium.copyWith(color: colors.textMuted),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(
            '保存',
            style: AppTypography.bodySemiBold.copyWith(color: colors.accent),
          ),
        ),
      ],
    ),
  );
  if (confirmed == true && textCtrl.text.trim().isNotEmpty) {
    await controller.renameTask(task.id, textCtrl.text.trim());
  }
  textCtrl.dispose();
}

Future<void> showDeleteTaskDialog(
  BuildContext context,
  DownloadsController controller,
  DownloadTask task,
) async {
  var deleteLocal = false;
  final colors = context.appColors;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AlertDialog(
        backgroundColor: colors.bgSurface,
        title: Text(
          '删除任务',
          style: AppTypography.title.copyWith(color: colors.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '确定移除「${task.name}」？',
              style: AppTypography.body.copyWith(color: colors.textPrimary),
            ),
            if (task.outputPath != null && task.outputPath!.isNotEmpty) ...[
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: deleteLocal,
                onChanged: (v) =>
                    setDialogState(() => deleteLocal = v ?? false),
                title: Text(
                  '同时删除本地视频文件',
                  style: AppTypography.meta.copyWith(color: colors.textMuted),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              '取消',
              style: AppTypography.bodyMedium.copyWith(color: colors.textMuted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              '删除',
              style: AppTypography.bodySemiBold.copyWith(
                color: colors.statusError,
              ),
            ),
          ),
        ],
      ),
    ),
  );
  if (confirmed == true) {
    await controller.deleteTask(task.id, deleteLocalFile: deleteLocal);
  }
}

/// 操作面板单行入口。
class ActionSheetTile extends StatelessWidget {
  const ActionSheetTile({
    super.key,
    required this.label,
    required this.onTap,
    this.isDanger = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.borderHairline)),
        ),
        alignment: Alignment.centerLeft,
        child: Text(
          label,
          style: AppTypography.bodyMedium.copyWith(
            color: isDanger ? colors.statusError : colors.textPrimary,
          ),
        ),
      ),
    );
  }
}
