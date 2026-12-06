import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 嗅探页未加载网页时的空态引导：明确提示操作入口，同时避免提前挂载 WebView 占内存。
class BrowserEmptyState extends StatelessWidget {
  const BrowserEmptyState({
    super.key,
    required this.historyCount,
    required this.onFocusUrlBar,
    required this.onOpenHistory,
  });

  final int historyCount;
  final VoidCallback onFocusUrlBar;
  final VoidCallback onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(AppIconKind.globe, size: 42, color: colors.textMuted),
            const SizedBox(height: 14),
            Text(
              '输入网址开始嗅探',
              style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              '在上方地址栏输入或粘贴视频页面链接，播放时自动捕获可下载媒体',
              textAlign: TextAlign.center,
              style: AppTypography.meta.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    key: const Key('emptyFocusUrlBtn'),
                    onPressed: onFocusUrlBar,
                    style: _actionStyle(colors),
                    child: const Text('输入网址', maxLines: 1, softWrap: false),
                  ),
                ),
                if (historyCount > 0)
                  SizedBox(
                    height: 44,
                    child: OutlinedButton(
                      key: const Key('emptyOpenHistoryBtn'),
                      onPressed: onOpenHistory,
                      style: _actionStyle(colors),
                      child: Text(
                        '浏览记录 ($historyCount)',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  ButtonStyle _actionStyle(AppColors colors) {
    return OutlinedButton.styleFrom(
      foregroundColor: colors.textPrimary,
      backgroundColor: colors.bgSurface,
      side: BorderSide(color: colors.borderHairline),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    );
  }
}
