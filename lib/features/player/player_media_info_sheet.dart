import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';

Future<void> showPlayerMediaInfoSheet(
  BuildContext context, {
  required double width,
  required double height,
  required double aspectRatio,
  required String codec,
}) {
  final colors = context.appColors;
  final size = width > 0 && height > 0
      ? '${width.round()} × ${height.round()}'
      : '播放源未提供';
  final ratio = aspectRatio > 0 ? '${aspectRatio.toStringAsFixed(2)}:1' : '未知';
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgSurface,
    builder: (_) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('画面与解码信息',
                style: AppTypography.title.copyWith(color: colors.textPrimary)),
            const SizedBox(height: 12),
            _InfoLine(label: '画面尺寸', value: size),
            _InfoLine(label: '源画面比例', value: ratio),
            _InfoLine(label: '视频编码', value: codec),
            _InfoLine(label: '解码器', value: '系统播放器自动选择'),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '当前播放器接口不提供实际硬解 / 软解状态。',
                style: AppTypography.meta.copyWith(color: colors.textMuted),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            child: Text(label,
                style: AppTypography.meta.copyWith(color: colors.textMuted)),
          ),
          Expanded(
            child: Text(value,
                style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary)),
          ),
        ],
      ),
    );
  }
}
