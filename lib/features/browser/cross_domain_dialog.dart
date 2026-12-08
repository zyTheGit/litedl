import 'package:flutter/material.dart';

import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 跨站确认结果：继续访问 / 取消 / 一键把目标域名加入嗅探黑名单。
enum CrossDomainPromptResult { proceed, cancel, blockDomain }

/// 跨站跳转二次确认弹框。
///
/// 独立成文件：`BrowserPage` 已接近 400 行上限（棘轮规则只减不增），而这块
/// 只是纯 UI，与页面状态无关。
Future<CrossDomainPromptResult> showCrossDomainPrompt(
  BuildContext context, {
  required String? fromHost,
  required String targetHost,
  required String targetUrl,
}) async {
  final result = await showDialog<CrossDomainPromptResult>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _CrossDomainDialog(
      fromHost: fromHost,
      targetHost: targetHost,
      targetUrl: targetUrl,
    ),
  );
  // 点遮罩关闭视为取消，与「取消」按钮等价。
  return result ?? CrossDomainPromptResult.cancel;
}

class _CrossDomainDialog extends StatelessWidget {
  const _CrossDomainDialog({
    required this.fromHost,
    required this.targetHost,
    required this.targetUrl,
  });

  final String? fromHost;
  final String targetHost;
  final String targetUrl;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return AlertDialog(
      backgroundColor: colors.bgSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.borderHairline),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      actionsPadding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      title: Row(
        children: [
          AppIcon(AppIconKind.externalOpen, size: 20, color: colors.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '确认跳转',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.title.copyWith(color: colors.textPrimary),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '目标地址与当前页面不属于同一站点，确认继续访问？',
            style: AppTypography.body.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: 12),
          _SiteLine(
            label: '当前站点',
            value: (fromHost == null || fromHost!.isEmpty) ? '—' : fromHost!,
            colors: colors,
          ),
          const SizedBox(height: 6),
          _SiteLine(
            label: '目标站点',
            value: targetHost,
            colors: colors,
            emphasized: true,
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: colors.bgSecondary,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: colors.borderHairline),
            ),
            child: Text(
              targetUrl,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.meta.copyWith(color: colors.textMuted),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '可在「设置 · 嗅探」中关闭该提醒',
            style: AppTypography.meta.copyWith(color: colors.textMuted),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(CrossDomainPromptResult.blockDomain),
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 44),
            foregroundColor: colors.statusError,
          ),
          child: Text(
            '加黑此域名',
            maxLines: 1,
            softWrap: false,
            style: AppTypography.metaSemiBold.copyWith(color: colors.statusError),
          ),
        ),
        SizedBox(
          height: 44,
          child: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(CrossDomainPromptResult.cancel),
            style: OutlinedButton.styleFrom(
              backgroundColor: colors.bgSecondary,
              side: BorderSide(color: colors.borderHairline),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              '取消',
              maxLines: 1,
              softWrap: false,
              style: AppTypography.metaSemiBold.copyWith(color: colors.textPrimary),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(CrossDomainPromptResult.proceed),
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              foregroundColor: colors.onAccent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              '继续访问',
              maxLines: 1,
              softWrap: false,
              style: AppTypography.metaSemiBold.copyWith(color: colors.onAccent),
            ),
          ),
        ),
      ],
    );
  }
}

class _SiteLine extends StatelessWidget {
  const _SiteLine({
    required this.label,
    required this.value,
    required this.colors,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final AppColors colors;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 64,
          child: Text(
            label,
            style: AppTypography.meta.copyWith(color: colors.textMuted),
          ),
        ),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (emphasized
                    ? AppTypography.metaSemiBold
                    : AppTypography.meta)
                .copyWith(color: colors.textPrimary),
          ),
        ),
      ],
    );
  }
}
