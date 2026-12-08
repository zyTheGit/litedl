import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 播放器画面填充与比例模式。
enum PlayerDisplayMode {
  contain('原始', BoxFit.contain, null),
  cover('铺满', BoxFit.cover, null),
  fill('拉伸', BoxFit.fill, null),
  ratio16x9('16:9', BoxFit.contain, 16 / 9),
  ratio4x3('4:3', BoxFit.contain, 4 / 3);

  const PlayerDisplayMode(this.label, this.fit, this.aspectRatio);

  final String label;
  final BoxFit fit;
  final double? aspectRatio;
}

/// 底栏画面比例/铺满切换按钮。
class PlayerDisplayButton extends StatelessWidget {
  const PlayerDisplayButton({
    super.key,
    required this.mode,
    required this.onSelected,
  });

  final PlayerDisplayMode mode;
  final ValueChanged<PlayerDisplayMode> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<PlayerDisplayMode>(
      tooltip: '画面比例',
      color: context.appColors.bgSurface,
      icon: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          mode.label,
          maxLines: 1,
          softWrap: false,
          style: AppTypography.bodyMedium.copyWith(color: Colors.white),
        ),
      ),
      onSelected: onSelected,
      itemBuilder: (context) => PlayerDisplayMode.values.map((item) {
        return PopupMenuItem<PlayerDisplayMode>(
          height: 44,
          value: item,
          child: Text(
            item.label,
            style: AppTypography.body.copyWith(
              color: item == mode
                  ? context.appColors.accent
                  : context.appColors.textPrimary,
            ),
          ),
        );
      }).toList(),
    );
  }
}
