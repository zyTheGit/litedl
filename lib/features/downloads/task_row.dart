import 'package:flutter/material.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/downloads/failure_detail_sheet.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

class TaskRow extends StatelessWidget {
  const TaskRow({
    super.key,
    required this.task,
    required this.index,
    required this.showDragHandle,
    required this.onPrimaryAction,
    required this.onMoreAction,
    required this.onShowFailureDetail,
    this.outputMissing = false,
    this.selectionMode = false,
    this.selected = false,
    this.onToggleSelect,
  });

  final DownloadTask task;
  final int index;
  final bool showDragHandle;
  final VoidCallback onPrimaryAction;
  final VoidCallback onMoreAction;
  final VoidCallback onShowFailureDetail;

  /// 已完成但输出文件已被外部删除/移动；标记丢失并允许重新下载。
  final bool outputMissing;
  final bool selectionMode;
  final bool selected;
  final VoidCallback? onToggleSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final metaParts = <String>[
      task.sourceType.displayLabel,
      if (task.qualityLabel.isNotEmpty) task.qualityLabel,
      if (task.codecLabel.isNotEmpty && task.codecLabel != 'UNKNOWN')
        task.codecLabel,
      task.targetFormat.wire,
      if (task.status == TaskStatus.completed && task.totalBytes > 0)
        formatBytes(task.totalBytes),
    ];

    final pct = (task.progress * 100).round().clamp(0, 100);
    final statusLeft = switch (task.status) {
      TaskStatus.downloading => '$pct% · ${formatSpeed(task.speedBytesPerSec)}',
      TaskStatus.queued => '排队中 · $pct%',
      TaskStatus.paused => '已暂停 · $pct%',
      TaskStatus.merging => '正在无损导出...',
      TaskStatus.failed => task.errorMsg ?? '下载失败',
      TaskStatus.completed => outputMissing ? '文件已丢失，可重新下载' : '已完成',
    };

    final statusColor = switch (task.status) {
      TaskStatus.downloading || TaskStatus.merging => colors.statusDownloading,
      TaskStatus.paused => colors.statusPaused,
      TaskStatus.failed => colors.statusError,
      TaskStatus.completed =>
        outputMissing ? colors.statusError : colors.statusCompleted,
      TaskStatus.queued => colors.textMuted,
    };

    final sizeRight = task.totalBytes > 0
        ? '${formatBytes(task.downloadedBytes)} / ${formatBytes(task.totalBytes)}'
        : (task.totalUnits > 0
            ? '${task.completedUnits} / ${task.totalUnits} 分片'
            : '');

    return InkWell(
      onTap: selectionMode ? onToggleSelect : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (selectionMode)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Checkbox(
                      value: selected,
                      onChanged: (_) => onToggleSelect?.call(),
                    ),
                  )
                else if (showDragHandle)
                  ReorderableDragStartListener(
                  index: index,
                  child: Container(
                    width: 32,
                    height: 44,
                    alignment: Alignment.centerLeft,
                    child: AppIcon(
                      AppIconKind.dragHandle,
                      size: 18,
                      color: colors.textMuted,
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  task.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyMedium.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _buildPrimaryButton(colors),
              const SizedBox(width: 8),
              IconButton(
                key: Key('more_${task.id}'),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: onMoreAction,
                tooltip: '更多操作',
                icon: AppIcon(
                  AppIconKind.more,
                  size: 20,
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.only(left: showDragHandle ? 32 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  metaParts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.tabular(
                    AppTypography.meta.copyWith(color: colors.textMuted),
                  ),
                ),
                if (task.status.isActiveTab) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value:
                          task.status == TaskStatus.merging ? null : task.progress,
                      minHeight: 3,
                      backgroundColor: colors.bgSecondary,
                      valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: task.status == TaskStatus.failed
                            ? FailureReasonLine(
                                message: statusLeft,
                                onTap: onShowFailureDetail,
                              )
                            : Text(
                                statusLeft,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.tabular(
                                  AppTypography.meta
                                      .copyWith(color: colors.textMuted),
                                ),
                              ),
                      ),
                      if (sizeRight.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          sizeRight,
                          style: AppTypography.tabular(
                            AppTypography.meta.copyWith(color: colors.textMuted),
                          ),
                        ),
                      ],
                    ],
                  ),
                ] else if (outputMissing) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      AppIcon(
                        AppIconKind.ban,
                        size: 13,
                        color: colors.statusError,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          statusLeft,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.meta.copyWith(
                            color: colors.statusError,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildPrimaryButton(AppColors colors) {
    final (icon, color, tooltip) = switch (task.status) {
      TaskStatus.downloading => (AppIconKind.pause, colors.accent, '暂停'),
      TaskStatus.queued => (AppIconKind.play, colors.accent, '置顶优先下载'),
      TaskStatus.paused => (AppIconKind.play, colors.textPrimary, '继续'),
      TaskStatus.failed => (AppIconKind.retry, colors.statusError, '重试'),
      TaskStatus.merging => (AppIconKind.pause, colors.textMuted, '导出中'),
      TaskStatus.completed => outputMissing
          ? (AppIconKind.retry, colors.statusError, '重新下载')
          : (AppIconKind.play, colors.statusCompleted, '播放'),
    };

    return IconButton(
      key: Key('primary_${task.id}'),
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      onPressed: task.status == TaskStatus.merging ? null : onPrimaryAction,
      tooltip: tooltip,
      icon: AppIcon(icon, size: 20, color: color),
    );
  }
}
