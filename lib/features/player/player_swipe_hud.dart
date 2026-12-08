import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

enum PlayerSwipeDimmerKind { brightness, volume }

/// 纵向拖动亮度和音量时的中央浮层：图标 + 百分比 + 细进度条。
class PlayerSwipeHud extends StatelessWidget {
  const PlayerSwipeHud({super.key, required this.kind, required this.value});

  final PlayerSwipeDimmerKind kind;
  final double value;

  @override
  Widget build(BuildContext context) {
    final fraction = value.clamp(0.0, 1.0).toDouble();
    final percent = (fraction * 100).round();
    final brightness = kind == PlayerSwipeDimmerKind.brightness;
    final icon = brightness
        ? AppIconKind.brightness
        : percent == 0
            ? AppIconKind.volumeOff
            : AppIconKind.volumeOn;
    return IgnorePointer(
      child: Container(
        key: Key(brightness ? 'brightnessHud' : 'volumeHud'),
        width: 148,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xB8000000),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppIcon(icon, size: 18, color: Colors.white),
                const SizedBox(width: 6),
                Text(
                  '$percent%',
                  maxLines: 1,
                  softWrap: false,
                  style: AppTypography.tabular(
                    AppTypography.bodyMedium.copyWith(color: Colors.white),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 3,
                backgroundColor: Colors.white24,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
