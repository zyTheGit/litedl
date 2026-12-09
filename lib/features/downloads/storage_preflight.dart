import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';

const int _minFreeStorageBytes = 200 * 1024 * 1024;

/// 判断存储空间是否偏低：
/// 当 [availableBytes] 与 [estimatedTaskBytes] 均大于 0 时，
/// 若可用空间不足预估体积的 2.2 倍或低于 200 MB，返回 true。
bool isStorageLow({
  required int availableBytes,
  required int estimatedTaskBytes,
}) {
  if (availableBytes <= 0 || estimatedTaskBytes <= 0) {
    return false;
  }
  if (availableBytes < _minFreeStorageBytes) {
    return true;
  }
  return availableBytes * 10 < estimatedTaskBytes * 22;
}

/// 当可用存储空间不足时弹窗向用户确认是否继续；空间充足则直接返回 true。
Future<bool> confirmLowStorageIfNeeded(
  BuildContext context, {
  required int availableBytes,
  required int estimatedTaskBytes,
}) async {
  if (!isStorageLow(
    availableBytes: availableBytes,
    estimatedTaskBytes: estimatedTaskBytes,
  )) {
    return true;
  }

  final colors = context.appColors;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      backgroundColor: colors.bgSurface,
      title: Text(
        '存储空间预警',
        style: AppTypography.title.copyWith(color: colors.textPrimary),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '当前可用空间：${formatBytes(availableBytes)}',
            style: AppTypography.tabular(
              AppTypography.body.copyWith(color: colors.statusError),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '任务预估体积：${formatBytes(estimatedTaskBytes)}',
            style: AppTypography.tabular(
              AppTypography.body.copyWith(color: colors.textPrimary),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '无损重封装需要预留 2.2 倍以上或至少 200 MB 临时空间，空间不足可能导致导出失败。',
            style: AppTypography.meta.copyWith(color: colors.textMuted),
          ),
        ],
      ),
      actions: [
        SizedBox(
          height: 44,
          child: TextButton(
            key: const Key('lowStorageCancelBtn'),
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('取消', maxLines: 1, softWrap: false),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 44,
          child: FilledButton(
            key: const Key('lowStorageContinueBtn'),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              foregroundColor: colors.onAccent,
            ),
            child: const Text('仍然继续', maxLines: 1, softWrap: false),
          ),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
