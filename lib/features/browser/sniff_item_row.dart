import 'package:flutter/material.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';

/// 嗅探结果列表单行（15px 来源名 + 13px 摘要 + 右侧 预览/下载 按钮）。
///
/// 直播流额外以 13px 红字提示「直播流不可完整下载」；探测中的候选显示「探测中…」。
class SniffItemRow extends StatelessWidget {
  const SniffItemRow({
    super.key,
    required this.item,
    required this.onPreview,
    required this.onDownload,
  });

  final SniffItem item;
  final VoidCallback onPreview;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final summary = item.summary;
    final source = item.pageName.isNotEmpty ? item.pageName : item.pageTitle;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _titleRow(colors),
                if (source.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.meta.copyWith(color: colors.textMuted),
                  ),
                ],
                const SizedBox(height: 3),
                _summary(colors, summary),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _actionButtons(colors),
        ],
      ),
    );
  }

  Widget _titleRow(AppColors colors) {
    return Row(
      children: [
        Expanded(
          child: Text(
            item.fileName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.bodySemiBold.copyWith(color: colors.textPrimary),
          ),
        ),
        if (item.isRecommended) ...[
          const SizedBox(width: 6),
          Text(
            '推荐',
            style: AppTypography.metaSemiBold.copyWith(color: colors.accent),
          ),
        ],
      ],
    );
  }

  Widget _summary(AppColors colors, SniffSummary? summary) {
    final parts = <String>[];
    if (item.sourceType != null) parts.add(item.sourceType!);
    if (summary != null) {
      if (summary.durationSec > 0) {
        parts.add(formatDuration(summary.durationSec));
      }
      if (summary.qualityLabel.isNotEmpty) parts.add(summary.qualityLabel);
      if (summary.codecLabel.isNotEmpty) parts.add(summary.codecLabel);
      if (summary.isLive) {
        parts.add('直播');
      } else {
        if (summary.totalBytes > 0) parts.add(formatBytes(summary.totalBytes));
        parts.add(summary.supportsRange ? '支持续传' : '不支持续传');
      }
    } else if (item.probing) {
      parts.add('探测中…');
    } else if (item.probeError != null) {
      parts.add('探测失败');
    }
    final line = parts.join(' · ');
    final text = Text(
      line.isEmpty ? '未知资源' : line,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTypography.meta.copyWith(color: colors.textMuted),
    );
    if (summary?.isLive != true) return text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        text,
        const SizedBox(height: 2),
        Text(
          '直播流不可完整下载',
          maxLines: 1,
          style: AppTypography.metaSemiBold.copyWith(color: colors.statusError),
        ),
      ],
    );
  }

  Widget _actionButtons(AppColors colors) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 76,
          height: 44,
          child: OutlinedButton(
            onPressed: onPreview,
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.textPrimary,
              side: const BorderSide(color: Color(0x33808080)),
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('预览', maxLines: 1, softWrap: false),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: 76,
          height: 44,
          child: FilledButton(
            onPressed: onDownload,
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              foregroundColor: colors.onAccent,
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('下载', maxLines: 1, softWrap: false),
          ),
        ),
      ],
    );
  }
}