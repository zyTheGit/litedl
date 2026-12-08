import 'package:flutter/material.dart';
import 'package:litedl/features/player/quality_selector.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 「自动适应网络」选项的返回值。
const int kResumeAutoQuality = -1;

/// 弹出画质选择弹层；返回档位下标、[kResumeAutoQuality] 或 null（取消）。
Future<int?> showPlayerQualityMenu(
  BuildContext context, {
  required List<PlayerQuality> options,
  required int selectedIndex,
  required bool pinned,
}) {
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: context.appColors.scrim,
    // 横屏可用高度仅约 390dp，默认 9/16 上限装不下「自适应 + 多档位」。
    isScrollControlled: true,
    builder: (ctx) {
      final colors = ctx.appColors;
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: colors.bgSurface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(18)),
              border: Border(top: BorderSide(color: colors.borderHairline)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '画质',
                          style: AppTypography.title.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        pinned ? '已固定当前画质' : '自动适应网络',
                        maxLines: 1,
                        softWrap: false,
                        style:
                            AppTypography.meta.copyWith(color: colors.textMuted),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.borderHairline),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _QualityRow(
                          label: '自动适应网络',
                          detail: '网络变慢时自动降一档',
                          selected: !pinned,
                          onTap: () => Navigator.of(ctx).pop(kResumeAutoQuality),
                        ),
                        for (var i = 0; i < options.length; i++) ...[
                          Divider(height: 1, color: colors.borderHairline),
                          _QualityRow(
                            label: options[i].label,
                            detail: options[i].detail,
                            selected: pinned && i == selectedIndex,
                            onTap: () => Navigator.of(ctx).pop(i),
                          ),
                        ],
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _QualityRow extends StatelessWidget {
  const _QualityRow({
    required this.label,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body.copyWith(
                      color: selected ? colors.accent : colors.textPrimary,
                    ),
                  ),
                  if (detail.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.meta.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (selected)
              AppIcon(AppIconKind.check, size: 18, color: colors.accent),
          ],
        ),
      ),
    );
  }
}

/// 画质自适应降级时的轻提示浮层。
class PlayerQualityHint extends StatelessWidget {
  const PlayerQualityHint({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        key: const Key('qualityHint'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xB8000000),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          style: AppTypography.metaMedium.copyWith(color: Colors.white),
        ),
      ),
    );
  }
}
