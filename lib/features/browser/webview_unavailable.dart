import 'package:flutter/material.dart';

import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// WebView 平台实现不可用（如 Widget 测试环境）时的降级占位。
class WebViewUnavailable extends StatelessWidget {
  const WebViewUnavailable({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(AppIconKind.globe, size: 40, color: colors.textMuted),
          const SizedBox(height: 12),
          Text(
            '浏览内核不可用',
            style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            '请在真机或模拟器上使用嗅探浏览器',
            style: AppTypography.meta.copyWith(color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}
