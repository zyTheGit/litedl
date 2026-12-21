import 'package:flutter/material.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 嗅探抽屉「批量清空」二次确认弹窗；true 表示用户确认。
Future<bool> showSniffBatchClearDialog(
  BuildContext context, {
  required int visibleCount,
}) async {
  final colors = context.appColors;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: colors.bgSurface,
      title: Text(
        '批量清空嗅探结果？',
        style: AppTypography.title.copyWith(color: colors.textPrimary),
      ),
      content: Text(
        '将清空当前标签页的全部嗅探结果（当前可见 $visibleCount 条），已下载的视频不受影响。',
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
            key: const Key('sniffBatchClearConfirmBtn'),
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

/// 清空当前标签页嗅探结果；仅影响内存中的候选列表。
Future<void> clearSniffResults({
  required BuildContext context,
  required SniffController sniff,
  required VoidCallback onDone,
}) async {
  final count = sniff.filterResult.visible.length;
  if (count == 0) return;
  final confirmed = await showSniffBatchClearDialog(context, visibleCount: count);
  if (!confirmed || !context.mounted) return;
  sniff.clearAll();
  if (!context.mounted) return;
  onDone();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('已清空 $count 条嗅探结果')),
  );
}
