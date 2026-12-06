import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 失败原因行：列表内单行省略，点击查看完整错误。
///
/// 列表宽度有限，底层异常（如 `Error during stop(), muxer would ...`）
/// 必然被截断，因此这里只承担"入口"职责，详情交给 [showFailureDetailSheet]。
class FailureReasonLine extends StatelessWidget {
  const FailureReasonLine({
    super.key,
    required this.message,
    required this.onTap,
  });

  final String message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      key: const Key('failureReasonTap'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Flexible(
              child: Text(
                message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.tabular(
                  AppTypography.meta.copyWith(color: colors.statusError),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '详情',
              maxLines: 1,
              softWrap: false,
              style: AppTypography.meta.copyWith(color: colors.accent),
            ),
          ],
        ),
      ),
    );
  }
}

/// 失败详情面板：错误原文 + 上下文 + 可复制的诊断信息。
Future<void> showFailureDetailSheet(
  BuildContext context, {
  required DownloadTask task,
  required DownloadsController controller,
}) {
  final colors = context.appColors;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: colors.scrim,
    isScrollControlled: true,
    builder: (sheetCtx) => ConstrainedBox(
      // 小屏上错误原文可能较长，限制在屏幕 86% 内并允许内部滚动。
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(sheetCtx).size.height * 0.86,
      ),
      child: _FailureDetailSheet(task: task, controller: controller),
    ),
  );
}

class _FailureDetailSheet extends StatelessWidget {
  const _FailureDetailSheet({required this.task, required this.controller});

  final DownloadTask task;
  final DownloadsController controller;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final error = (task.errorMsg ?? '').trim();
    final detail = error.isEmpty ? '下载失败（未记录错误信息）' : error;
    final hint = _hintFor(detail);

    return Container(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        border: Border(top: BorderSide(color: colors.borderHairline)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '失败详情',
                        maxLines: 1,
                        softWrap: false,
                        style: AppTypography.title.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: AppIcon(
                        AppIconKind.close,
                        size: 18,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _metaLine(colors, '任务', task.name),
                _metaLine(colors, '来源', _sourceLine()),
                _metaLine(colors, '进度', _progressLine()),
                const SizedBox(height: 14),
                Text(
                  '错误信息',
                  style: AppTypography.metaMedium.copyWith(
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 200),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.bgSecondary,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colors.borderHairline),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      detail,
                      key: const Key('failureDetailText'),
                      style: AppTypography.tabular(
                        AppTypography.meta.copyWith(color: colors.statusError),
                      ),
                    ),
                  ),
                ),
                if (hint != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    '可能原因',
                    style: AppTypography.metaMedium.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    hint,
                    style: AppTypography.meta.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ],
                if (task.sourceUrl.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    '视频地址',
                    style: AppTypography.metaMedium.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    task.sourceUrl,
                    maxLines: 2,
                    style: AppTypography.tabular(
                      AppTypography.meta.copyWith(color: colors.textMuted),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('copyFailureDetailBtn'),
                        onPressed: () => _copy(context),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                          foregroundColor: colors.textPrimary,
                          side: BorderSide(color: colors.borderHairline),
                        ),
                        child: const Text('复制详情', maxLines: 1, softWrap: false),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('retryFromFailureDetailBtn'),
                        onPressed: () {
                          Navigator.of(context).pop();
                          controller.retryTask(task.id);
                        },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                          backgroundColor: colors.accent,
                          foregroundColor: colors.onAccent,
                        ),
                        icon: AppIcon(
                          AppIconKind.retry,
                          size: 16,
                          color: colors.onAccent,
                        ),
                        label: const Text('重试', maxLines: 1, softWrap: false),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _metaLine(AppColors colors, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 44,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: AppTypography.meta.copyWith(color: colors.textMuted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.meta.copyWith(color: colors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }

  String _sourceLine() {
    final parts = <String>[
      task.sourceType.displayLabel,
      if (task.qualityLabel.isNotEmpty) task.qualityLabel,
      if (task.codecLabel.isNotEmpty && task.codecLabel != 'UNKNOWN')
        task.codecLabel,
      task.targetFormat.wire,
    ];
    return parts.join(' · ');
  }

  String _progressLine() {
    if (task.totalUnits > 0) {
      final bytes = task.totalBytes > 0
          ? '，${formatBytes(task.downloadedBytes)}'
          : '';
      return '${task.completedUnits} / ${task.totalUnits} 分片$bytes';
    }
    if (task.totalBytes > 0) {
      return '${formatBytes(task.downloadedBytes)} / ${formatBytes(task.totalBytes)}';
    }
    return '未开始传输';
  }

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: _copyPayload()));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制失败详情'), duration: Duration(seconds: 2)),
    );
  }

  /// 复制出去的内容要能独立说明问题，方便直接贴给他人排查。
  String _copyPayload() {
    final b = StringBuffer()
      ..writeln('LiteDL 任务失败详情')
      ..writeln('任务：${task.name}')
      ..writeln('来源：${_sourceLine()}')
      ..writeln('进度：${_progressLine()}')
      ..writeln('状态：${_statusLabel(task.status)}');
    if (task.sourceUrl.isNotEmpty) {
      b.writeln('视频地址：${task.sourceUrl}');
    }
    if (task.outputPath != null && task.outputPath!.isNotEmpty) {
      b.writeln('输出路径：${task.outputPath}');
    }
    b.writeln('错误信息：${(task.errorMsg ?? '未记录').trim()}');
    final hint = _hintFor(task.errorMsg ?? '');
    if (hint != null) {
      b.writeln('提示：$hint');
    }
    return b.toString().trimRight();
  }

  String _statusLabel(TaskStatus status) => switch (status) {
    TaskStatus.failed => '失败',
    TaskStatus.completed => '已完成',
    TaskStatus.downloading => '下载中',
    TaskStatus.paused => '已暂停',
    TaskStatus.queued => '排队中',
    TaskStatus.merging => '导出中',
  };

  /// 按关键字给出可执行的处置建议；命中不了就不猜。
  String? _hintFor(String message) {
    final m = message.toLowerCase();
    if (m.isEmpty) return null;
    // 同一类 MP4 封装失败在真机上出现过三种文案：
    // "Missing codec specific data"、"codec specific data was missing"、
    // "Error during stop(), muxer would have stopped already"（均伴随 -1007）。
    if (m.contains('codec specific data') ||
        m.contains('-1007') ||
        m.contains('error during stop()') ||
        m.contains('muxer would have stopped already')) {
      return '导出器在收尾时失败（MP4 封装缺少 SPS/PPS 或样本被提前截断）。'
          '可先改选 MKV 格式重新导出（MKV 支路已修复），或直接重试一次。';
    }
    if (m.contains('临时文件缺失')) {
      return '临时分片已被清理，无法再次合并。请删除任务后重新下载。';
    }
    if (m.contains('不支持的输入输出组合')) {
      return '当前分片类型与目标容器不兼容（例如 fMP4 分片无法直接封成 TS）。请改选 MP4 或 MKV 后再导出。';
    }
    if (m.contains('403') || m.contains('forbidden')) {
      return '服务器拒绝了请求（403），通常是链接过期或需要 Referer/Cookie。请重新从嗅探页捕获新的播放地址。';
    }
    if (m.contains('404') || m.contains('not found')) {
      return '资源已不存在（404），链接可能已失效。请重新捕获地址。';
    }
    if (m.contains('timeout') || m.contains('timed out')) {
      return '请求超时，多为网络波动或服务端限速。可在设置中调低并发后重试。';
    }
    if (m.contains('no space') || m.contains('enospc')) {
      return '存储空间不足，请清理后重试。';
    }
    if (m.contains('permission') || m.contains('eacces')) {
      return '没有写入下载目录的权限。请在设置页重新选择保存目录。';
    }
    return null;
  }
}
