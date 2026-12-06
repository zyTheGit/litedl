import 'package:flutter/material.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/downloads/downloads_empty_state.dart';
import 'package:litedl/features/downloads/failure_detail_sheet.dart';
import 'package:litedl/features/downloads/task_action_sheet.dart';
import 'package:litedl/features/downloads/task_sheet.dart';

import 'package:litedl/features/player/video_player_page.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';
import 'package:litedl/shared/widgets/segmented_control.dart';

enum _DownloadFilter { active, completed }

class DownloadsPage extends StatefulWidget {
  const DownloadsPage({
    super.key,
    required this.controller,
  });

  final DownloadsController controller;

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  _DownloadFilter _filter = _DownloadFilter.active;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final active = widget.controller.activeTasks;
        final completed = widget.controller.completedTasks;

        return Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              decoration: BoxDecoration(
                color: colors.bgSurface,
                border: Border(bottom: BorderSide(color: colors.borderHairline)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '下载',
                    style: AppTypography.title.copyWith(color: colors.textPrimary),
                  ),
                  FilledButton.icon(
                    key: const Key('openNewTaskBtn'),
                    onPressed: () => showCreateTaskSheet(context, widget.controller),
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.onAccent,
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      tapTargetSize: MaterialTapTargetSize.padded,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: AppIcon(AppIconKind.plus, size: 15, color: colors.onAccent),
                    label: Text(
                      '新建',
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.metaSemiBold.copyWith(
                        color: colors.onAccent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              color: colors.bgSurface,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: SegmentedControl<_DownloadFilter>(
                value: _filter,
                onChanged: (next) => setState(() => _filter = next),
                options: [
                  SegmentOption(
                    value: _DownloadFilter.active,
                    label: '下载中 (${active.length})',
                  ),
                  SegmentOption(
                    value: _DownloadFilter.completed,
                    label: '已完成 (${completed.length})',
                  ),
                ],
              ),
            ),
            Expanded(
              child: _filter == _DownloadFilter.active
                  ? _buildActiveList(context, active)
                  : _buildCompletedList(context, completed),
            ),
          ],
        );
      },
    );
  }

  Widget _buildActiveList(BuildContext context, List<DownloadTask> active) {
    final colors = context.appColors;
    if (active.isEmpty) {
      return DownloadsEmptyState(
        onCreateTask: () => showCreateTaskSheet(context, widget.controller),
      );
    }

    final showDragHandle = active.length >= 2;
    return ReorderableListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      buildDefaultDragHandles: false,
      itemCount: active.length,
      onReorderItem: (oldIdx, newIdx) => widget.controller.reorderActiveTasks(oldIdx, newIdx),
      itemBuilder: (context, index) {
        final task = active[index];
        return Container(
          key: ValueKey(task.id),
          decoration: BoxDecoration(
            color: colors.bgSurface,
            border: Border(bottom: BorderSide(color: colors.borderHairline)),
          ),
          child: _TaskRow(
            task: task,
            index: index,
            showDragHandle: showDragHandle,
            onPrimaryAction: () => _handlePrimaryAction(context, task),
            onMoreAction: () => showTaskActionSheet(context, widget.controller, task),
            onShowFailureDetail: () => showFailureDetailSheet(
              context,
              task: task,
              controller: widget.controller,
            ),
          ),
        );
      },
    );
  }

  Widget _buildCompletedList(BuildContext context, List<DownloadTask> completed) {
    final colors = context.appColors;
    if (completed.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            '暂无已完成视频',
            style: AppTypography.body.copyWith(color: colors.textMuted),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: completed.length,
      separatorBuilder: (_, _) => Divider(
        height: 1,
        thickness: 1,
        color: colors.borderHairline,
      ),
      itemBuilder: (context, index) {
        final task = completed[index];
        return Container(
          color: colors.bgSurface,
          child: _TaskRow(
            task: task,
            index: index,
            showDragHandle: false,
            onPrimaryAction: () => _handlePrimaryAction(context, task),
            onMoreAction: () => showTaskActionSheet(context, widget.controller, task),
            onShowFailureDetail: () => showFailureDetailSheet(
              context,
              task: task,
              controller: widget.controller,
            ),
          ),
        );
      },
    );
  }

  Future<void> _handlePrimaryAction(BuildContext context, DownloadTask task) async {
    switch (task.status) {
      case TaskStatus.downloading:
        await widget.controller.pauseTask(task.id);
      case TaskStatus.queued:
        await widget.controller.prioritizeTask(task.id);
      case TaskStatus.paused:
        await widget.controller.resumeTask(task.id);
      case TaskStatus.failed:
        await widget.controller.retryTask(task.id);
      case TaskStatus.merging:
        break;
      case TaskStatus.completed:
        final path = task.outputPath;
        if (path != null && path.isNotEmpty) {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => VideoPlayerPage(
                source: path,
                title: task.name,
                downloadsController: widget.controller,
              ),
            ),
          );
        }
    }
  }

}

class _TaskRow extends StatelessWidget {
  const _TaskRow({
    required this.task,
    required this.index,
    required this.showDragHandle,
    required this.onPrimaryAction,
    required this.onMoreAction,
    required this.onShowFailureDetail,
  });

  final DownloadTask task;
  final int index;
  final bool showDragHandle;
  final VoidCallback onPrimaryAction;
  final VoidCallback onMoreAction;
  final VoidCallback onShowFailureDetail;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final metaParts = <String>[
      task.sourceType.displayLabel,
      if (task.qualityLabel.isNotEmpty) task.qualityLabel,
      if (task.codecLabel.isNotEmpty && task.codecLabel != 'UNKNOWN') task.codecLabel,
      task.targetFormat.wire,
      if (task.status == TaskStatus.completed && task.totalBytes > 0) formatBytes(task.totalBytes),
    ];

    final pct = (task.progress * 100).round().clamp(0, 100);
    final statusLeft = switch (task.status) {
      TaskStatus.downloading => '$pct% · ${formatSpeed(task.speedBytesPerSec)}',
      TaskStatus.queued => '排队中 · $pct%',
      TaskStatus.paused => '已暂停 · $pct%',
      TaskStatus.merging => '正在无损导出...',
      TaskStatus.failed => task.errorMsg ?? '下载失败',
      TaskStatus.completed => '已完成',
    };

    final statusColor = switch (task.status) {
      TaskStatus.downloading || TaskStatus.merging => colors.statusDownloading,
      TaskStatus.paused => colors.statusPaused,
      TaskStatus.failed => colors.statusError,
      TaskStatus.completed => colors.statusCompleted,
      TaskStatus.queued => colors.textMuted,
    };

    final sizeRight = task.totalBytes > 0
        ? '${formatBytes(task.downloadedBytes)} / ${formatBytes(task.totalBytes)}'
        : (task.totalUnits > 0 ? '${task.completedUnits} / ${task.totalUnits} 分片' : '');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (showDragHandle)
                ReorderableDragStartListener(
                  index: index,
                  child: Container(
                    width: 32,
                    height: 44,
                    alignment: Alignment.centerLeft,
                    child: AppIcon(AppIconKind.dragHandle, size: 18, color: colors.textMuted),
                  ),
                ),
              Expanded(
                child: Text(
                  task.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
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
                icon: AppIcon(AppIconKind.more, size: 20, color: colors.textMuted),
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
                      value: task.status == TaskStatus.merging ? null : task.progress,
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
                                  AppTypography.meta.copyWith(color: colors.textMuted),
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
                ],
              ],
            ),
          ),
        ],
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
      TaskStatus.completed => (AppIconKind.play, colors.statusCompleted, '播放'),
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

