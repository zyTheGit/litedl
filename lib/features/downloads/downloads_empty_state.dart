import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 下载中列表为空时的居中引导：提供轻量快捷新建按钮，与嗅探页空态保持一致。
class DownloadsEmptyState extends StatelessWidget {
  const DownloadsEmptyState({
    super.key,
    required this.onCreateTask,
  });

  final VoidCallback onCreateTask;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(AppIconKind.download, size: 42, color: colors.textMuted),
            const SizedBox(height: 14),
            Text(
              '暂无进行中任务',
              style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              '粘贴视频链接新建任务，或前往嗅探页捕获网页视频',
              textAlign: TextAlign.center,
              style: AppTypography.meta.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: 18),
            SizedBox(
              height: 44,
              child: OutlinedButton.icon(
                key: const Key('emptyNewTaskBtn'),
                onPressed: onCreateTask,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.textPrimary,
                  backgroundColor: colors.bgSurface,
                  side: BorderSide(color: colors.borderHairline),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: AppIcon(AppIconKind.plus, size: 16, color: colors.textPrimary),
                label: const Text('新建任务', maxLines: 1, softWrap: false),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
