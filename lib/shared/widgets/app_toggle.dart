import 'package:flutter/material.dart';

import 'package:litedl/shared/theme/app_theme.dart';

/// 紧凑开关：38×22 轨道 + 16 圆形滑块，替代视觉偏重的 Material `Switch`。
///
/// 命中区固定 44×44，满足最小可点击热区要求；轨道按 `AppColors` 语义色绘制，
/// 关闭态为 `bgSecondary` 填充 + `borderHairline` 描边，开启态为 `accent` 实心。
class AppToggle extends StatelessWidget {
  const AppToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  static const double _trackWidth = 38;
  static const double _trackHeight = 22;
  static const double _knobSize = 16;
  static const double _hitSize = 44;

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final interactive = onChanged != null;
    const duration = Duration(milliseconds: 160);

    return Semantics(
      label: semanticLabel,
      toggled: value,
      enabled: interactive,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: interactive ? () => onChanged!(!value) : null,
        child: SizedBox(
          width: _hitSize,
          height: _hitSize,
          child: Center(
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOut,
              width: _trackWidth,
              height: _trackHeight,
              padding: const EdgeInsets.symmetric(horizontal: 3),
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              decoration: BoxDecoration(
                color: value ? colors.accent : colors.bgSecondary,
                borderRadius: BorderRadius.circular(_trackHeight / 2),
                border: Border.all(
                  color: value ? colors.accent : colors.borderHairline,
                ),
              ),
              child: AnimatedContainer(
                duration: duration,
                curve: Curves.easeOut,
                width: _knobSize,
                height: _knobSize,
                decoration: BoxDecoration(
                  color: value ? colors.onAccent : colors.textMuted,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
