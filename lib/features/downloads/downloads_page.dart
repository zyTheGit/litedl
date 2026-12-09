import 'dart:async';

import 'package:flutter/material.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/downloads/batch_import_sheet.dart';
import 'package:litedl/features/downloads/downloads_batch_bar.dart';
import 'package:litedl/features/downloads/clipboard_video_link_detector.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/downloads/downloads_empty_state.dart';
import 'package:litedl/features/downloads/downloads_search_bar.dart';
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
  String _searchQuery = '';
  bool _multiSelect = false;
  final _clipboardLinkDetector = ClipboardVideoLinkDetector();
  final Set<String> _selectedIds = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_clipboardLinkDetector.check(context, widget.controller));
    });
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
      unawaited(_clipboardLinkDetector.check(context, widget.controller));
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
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _headerActionButton(
                    buttonKey: const Key('openBatchImportBtn'),
                    colors: colors,
                    icon: AppIconKind.download,
                    label: '批量',
                    primary: false,
                    onPressed: () => showBatchImportSheet(
                      context,
                      defaultFormat: widget.controller.config.defaultFormat,
                      onImport: (urls, fmt) =>
                          widget.controller.importBatchUrls(urls, fmt),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _headerActionButton(
                    buttonKey: const Key('openNewTaskBtn'),
                    colors: colors,
                    icon: AppIconKind.plus,
                    label: '新建',
                    onPressed: () => showCreateTaskSheet(context, widget.controller),
                  ),
                ],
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
              final q = _searchQuery.trim().toLowerCase();
              final currentRaw =
                  _filter == _DownloadFilter.active ? active : completed;
              final filtered = q.isEmpty
                  ? currentRaw
                  : currentRaw
                      .where((t) =>
                          t.name.toLowerCase().contains(q) ||
                          t.sourceUrl.toLowerCase().contains(q))
                      .toList();
              final visibleIds = filtered.map((e) => e.id).toSet();
              final selectedVisible =
                  _selectedIds.where(visibleIds.contains).toList();

              return Column(
                children: [
                  Container(
                    color: colors.bgSurface,
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                    child: SegmentedControl<_DownloadFilter>(
                      value: _filter,
                      onChanged: (next) {
                        setState(() {
                          _filter = next;
                          _selectedIds.clear();
                        });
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
                  if (currentRaw.isNotEmpty || q.isNotEmpty)
                    DownloadsSearchBar(
                      initialQuery: _searchQuery,
                      isMultiSelectMode: _multiSelect,
                      onChanged: (val) => setState(() => _searchQuery = val),
                      onToggleMultiSelect: () => setState(() {
                        _multiSelect = !_multiSelect;
                        if (!_multiSelect) _selectedIds.clear();
                      }),
                    ),
                  if (_multiSelect)
                    DownloadsMultiSelectBar(
                      selectedCount: selectedVisible.length,
                      totalCount: filtered.length,
                      onSelectAll: () => setState(() {
                        _selectedIds.addAll(visibleIds);
                      }),
                      onClearSelection: () => setState(() {
                        _selectedIds.clear();
                      }),
                      onPauseSelected: () =>
                          widget.controller.pauseTasks(selectedVisible),
                      onResumeSelected: () =>
                          widget.controller.resumeTasks(selectedVisible),
                      onRetrySelected: () =>
                          widget.controller.retryTasks(selectedVisible),
                      onDeleteSelected: () async {
                        await widget.controller.deleteTasks(selectedVisible);
                        if (mounted) {
                          setState(() {
                            _selectedIds.clear();
                            _multiSelect = false;
                          });
                        }
                      },
                    )
                  else if (_filter == _DownloadFilter.active)
                    DownloadsBatchBar(
                      showBatchActions: active.length >= 2 && q.isEmpty,
                      hasRunning: active.any((t) =>
                          t.status == TaskStatus.downloading ||
                          t.status == TaskStatus.queued),
                      hasPaused: active.any((t) =>
                          t.status == TaskStatus.paused ||
                          t.status == TaskStatus.failed),
                      onPauseAll: widget.controller.pauseAllTasks,
                      onResumeAll: widget.controller.resumeAllTasks,
                    ),
                  Expanded(
                    child: _filter == _DownloadFilter.active
                        ? _buildActiveList(context, filtered, q.isNotEmpty)
                        : _buildCompletedList(context, filtered, q.isNotEmpty),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildActiveList(
    BuildContext context,
    List<DownloadTask> active,
    bool hasSearch,
  ) {
    final colors = context.appColors;
    if (active.isEmpty) {
      if (hasSearch) {
        return Center(
          child: Text(
            '未找到匹配任务',
            style: AppTypography.body.copyWith(color: colors.textMuted),
          ),
        );
      }
      return DownloadsEmptyState(
        onCreateTask: () => showCreateTaskSheet(context, widget.controller),
      );
    }

    final showDragHandle = active.length >= 2 && !hasSearch && !_multiSelect;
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
              selectionMode: _multiSelect,
              selected: _selectedIds.contains(task.id),
              onToggleSelect: () => setState(() {
                if (!_selectedIds.remove(task.id)) _selectedIds.add(task.id);
              }),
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

  Widget _buildCompletedList(
    BuildContext context,
    List<DownloadTask> completed,
    bool hasSearch,
  ) {
    final colors = context.appColors;
    if (completed.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            hasSearch ? '未找到匹配任务' : '暂无已完成视频',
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
            selectionMode: _multiSelect,
            selected: _selectedIds.contains(task.id),
            onToggleSelect: () => setState(() {
              if (!_selectedIds.remove(task.id)) _selectedIds.add(task.id);
            }),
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
                source: path, title: task.name,
                autoLandscape: true, downloadsController: widget.controller,
              ),
            ),
          );
        }
    }
  }

  Widget _headerActionButton({
    required Key buttonKey,
    required AppColors colors,
    required AppIconKind icon,
    required String label,
    required VoidCallback onPressed,
    bool primary = true,
  }) {
    final bg = primary ? colors.accent : colors.bgSecondary;
    final fg = primary ? colors.onAccent : colors.textPrimary;
    return FilledButton.icon(
      key: buttonKey,
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        side: primary ? BorderSide.none : BorderSide(color: colors.borderHairline),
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
