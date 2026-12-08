import 'dart:async';

import 'package:flutter/material.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/downloads/downloads_batch_bar.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/downloads/downloads_empty_state.dart';
import 'package:litedl/features/downloads/failure_detail_sheet.dart';
import 'package:litedl/features/downloads/task_action_sheet.dart';
import 'package:litedl/features/downloads/task_row.dart';
import 'package:litedl/features/downloads/task_sheet.dart';

import 'package:litedl/features/player/video_player_page.dart';
import 'package:litedl/shared/theme/app_theme.dart';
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

class _DownloadsPageState extends State<DownloadsPage>
    with WidgetsBindingObserver {
  _DownloadFilter _filter = _DownloadFilter.active;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 用户可能在文件管理器里删除了已完成文件，回到前台时重新核对。
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.controller.refreshMissingFiles());
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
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
        Expanded(
          child: AnimatedBuilder(
            animation: widget.controller,
            builder: (context, _) {
              final active = widget.controller.activeTasks;
              final completed = widget.controller.completedTasks;

              return Column(
                children: [
                  Container(
                    color: colors.bgSurface,
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                    child: SegmentedControl<_DownloadFilter>(
                      value: _filter,
                      onChanged: (next) {
                        setState(() => _filter = next);
                        if (next == _DownloadFilter.completed) {
                          unawaited(widget.controller.refreshMissingFiles());
                        }
                      },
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
                        ? Column(
                            children: [
                              DownloadsBatchBar(
                                showBatchActions: active.length >= 2,
                                hasRunning: active.any((t) =>
                                    t.status == TaskStatus.downloading ||
                                    t.status == TaskStatus.queued),
                                hasPaused: active.any((t) =>
                                    t.status == TaskStatus.paused ||
                                    t.status == TaskStatus.failed),
                                onPauseAll: widget.controller.pauseAllTasks,
                                onResumeAll: widget.controller.resumeAllTasks,
                              ),
                              Expanded(child: _buildActiveList(context, active)),
                            ],
                          )
                        : _buildCompletedList(context, completed),
                  ),
                ],
              );
            },
          ),
        ),
      ],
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
        return RepaintBoundary(
          key: ValueKey(task.id),
          child: Container(
            decoration: BoxDecoration(
              color: colors.bgSurface,
              border: Border(bottom: BorderSide(color: colors.borderHairline)),
            ),
            child: TaskRow(
            task: task,
            index: index,
            showDragHandle: showDragHandle,
            outputMissing: widget.controller.isOutputMissing(task.outputPath),
            onPrimaryAction: () => _handlePrimaryAction(context, task),
            onMoreAction: () => showTaskActionSheet(context, widget.controller, task),
            onShowFailureDetail: () => showFailureDetailSheet(
              context,
              task: task,
              controller: widget.controller,
            ),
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
          child: TaskRow(
            task: task,
            index: index,
            showDragHandle: false,
            outputMissing: widget.controller.isOutputMissing(task.outputPath),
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
        if (path != null &&
            path.isNotEmpty &&
            widget.controller.isOutputMissing(path)) {
          await showCreateTaskSheet(
            context,
            widget.controller,
            initialUrl: task.selectedVariantUrl,
            initialHeaders: task.headers,
          );
          return;
        }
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
