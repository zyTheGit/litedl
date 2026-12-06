import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:litedl/shared/theme/app_theme.dart';

class _FullWidthTrackShape extends RoundedRectSliderTrackShape {
  const _FullWidthTrackShape();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final trackHeight = sliderTheme.trackHeight ?? 4;
    final trackTop = offset.dy + (parentBox.size.height - trackHeight) / 2;
    const inset = 8.0;
    final width = (parentBox.size.width - inset * 2).clamp(0.0, double.infinity);
    return Rect.fromLTWH(offset.dx + inset, trackTop, width, trackHeight);
  }
}

/// 单任务最大线程数调节行：拖动时气泡实时显示当前线程数、按步进给触感阻力反馈，并附关键刻度标尺。
class ThreadSliderRow extends StatefulWidget {
  const ThreadSliderRow({
    super.key,
    required this.threads,
    required this.onChanged,
    this.onStepHaptic,
  });

  final int threads;
  final ValueChanged<int> onChanged;
  final void Function(int value, {required bool major})? onStepHaptic;

  @override
  State<ThreadSliderRow> createState() => _ThreadSliderRowState();
}

class _ThreadSliderRowState extends State<ThreadSliderRow> {
  int? _draftThreads;

  void _emitHaptic(int step) {
    final major = step == 1 || step == 8 || step == 16 || step == 32;
    final custom = widget.onStepHaptic;
    if (custom != null) {
      custom(step, major: major);
      return;
    }
    unawaited(
      major ? HapticFeedback.lightImpact() : HapticFeedback.selectionClick(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final current = (_draftThreads ?? widget.threads).clamp(1, 32);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '单任务最大线程数',
                      style: AppTypography.bodyMedium
                          .copyWith(color: colors.textPrimary),
                    ),
                    Text(
                      '支持 1 至 32 并发连接，建议保持 8',
                      style:
                          AppTypography.meta.copyWith(color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              Text(
                '$current 线程',
                key: const Key('threadsValLabel'),
                style: AppTypography.tabular(
                  AppTypography.metaSemiBold.copyWith(color: colors.accent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackShape: const _FullWidthTrackShape(),
              trackHeight: 4,
              activeTrackColor: colors.accent,
              inactiveTrackColor: colors.bgSecondary,
              tickMarkShape: const RoundSliderTickMarkShape(tickMarkRadius: 1.5),
              activeTickMarkColor: colors.onAccent.withValues(alpha: 0.45),
              inactiveTickMarkColor: colors.textMuted.withValues(alpha: 0.35),
              thumbColor: colors.accent,
              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 8,
                elevation: 1,
                pressedElevation: 3,
              ),
              overlayColor: colors.accent.withValues(alpha: 0.14),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
              showValueIndicator: ShowValueIndicator.onlyForDiscrete,
              valueIndicatorShape: const PaddleSliderValueIndicatorShape(),
              valueIndicatorColor: colors.textPrimary,
              valueIndicatorTextStyle: AppTypography.tabular(
                AppTypography.metaSemiBold.copyWith(color: colors.bgSurface),
              ),
            ),
            child: Slider(
              key: const Key('threadsSlider'),
              value: current.toDouble(),
              min: 1,
              max: 32,
              divisions: 31,
              label: '$current 线程',
              onChanged: (v) {
                final next = v.round().clamp(1, 32);
                if (next == current) return;
                _emitHaptic(next);
                setState(() => _draftThreads = next);
              },
              onChangeEnd: (v) {
                final finalVal = v.round().clamp(1, 32);
                setState(() => _draftThreads = null);
                if (finalVal != widget.threads) {
                  widget.onChanged(finalVal);
                }
              },
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              const inset = 8.0;
              final maxW = constraints.maxWidth;
              final trackW = (maxW - inset * 2).clamp(0.0, double.infinity);
              Text markerText(int val, String label) {
                final active = current == val;
                return Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: AppTypography.tabular(
                    AppTypography.meta.copyWith(
                      color: active ? colors.accent : colors.textMuted,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                );
              }

              Widget centeredMarker(int val, String label, double boxWidth) {
                final centerX = inset + trackW * ((val - 1) / 31.0);
                final left = (centerX - boxWidth / 2).clamp(0.0, maxW - boxWidth);
                return Positioned(
                  left: left,
                  width: boxWidth,
                  child: Center(child: markerText(val, label)),
                );
              }

              return SizedBox(
                height: 20,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(left: 0, child: markerText(1, '1')),
                    centeredMarker(8, '8 推荐', 60),
                    centeredMarker(16, '16', 36),
                    Positioned(right: 0, child: markerText(32, '32')),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
