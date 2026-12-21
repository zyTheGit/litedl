import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 嗅探抽屉顶栏：结果计数 + 批量下载 + 批量清空 + 关闭。
class SniffHeaderRow extends StatelessWidget {
  const SniffHeaderRow({
    super.key,
    required this.count,
    required this.canClear,
    this.canBatch = false,
    required this.onClear,
    this.onBatch,
  });

  final int count;
  final bool canClear;
  final bool canBatch;
  final VoidCallback onClear;
  final VoidCallback? onBatch;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '嗅探结果 ($count)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              style: AppTypography.title.copyWith(color: colors.textPrimary),
            ),
          ),
          const SizedBox(width: 8),
          if (canBatch && onBatch != null)
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: onBatch,
                style: TextButton.styleFrom(
                  foregroundColor: colors.accent,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: const Text('批量', maxLines: 1, softWrap: false),
              ),
            ),
          SizedBox(
            height: 44,
            child: TextButton(
              key: const Key('sniffBatchClearBtn'),
              onPressed: canClear ? onClear : null,
              style: TextButton.styleFrom(
                foregroundColor: colors.textPrimary,
                disabledForegroundColor:
                    colors.textMuted.withValues(alpha: 0.4),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              child: const Text('清空', maxLines: 1, softWrap: false),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: '关闭',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const AppIcon(AppIconKind.close),
            color: colors.textMuted,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          ),
        ],
      ),
    );
  }
}
