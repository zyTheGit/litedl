import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 全屏播放器倍速按钮（0.5x～2.0x 弹出菜单）。
class PlayerSpeedButton extends StatelessWidget {
  const PlayerSpeedButton({
    super.key,
    required this.speed,
    required this.onSelected,
  });

  final double speed;
  final ValueChanged<double> onSelected;

  static const _speeds = [0.5, 1.0, 1.25, 1.5, 2.0];

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<double>(
      tooltip: '倍速',
      color: context.appColors.bgSurface,
      icon: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          _label(speed),
          maxLines: 1,
          softWrap: false,
          style: AppTypography.bodyMedium.copyWith(color: Colors.white),
        ),
      ),
      onSelected: onSelected,
      itemBuilder: (context) => _speeds.map((item) {
        return PopupMenuItem<double>(
          height: 44,
          value: item,
          child: Text(
            _label(item),
            style: AppTypography.body.copyWith(
              color: item == speed
                  ? context.appColors.accent
                  : context.appColors.textPrimary,
            ),
          ),
        );
      }).toList(),
    );
  }

  static String _label(double speed) {
    final text = speed.toStringAsFixed(2);
    final trimmed =
        text.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    return '${trimmed}x';
  }
}
