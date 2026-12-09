import 'package:flutter/material.dart';
import 'package:litedl/features/player/player_status_views.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 全屏播放器顶栏：返回、标题、外部打开 / 分享。
class PlayerTopBar extends StatelessWidget {
  const PlayerTopBar({
    super.key,
    required this.title,
    required this.showActions,
    required this.onBack,
    required this.onOpenExternal,
    required this.onShare,
    this.onShowInfo,
  });

  final String title;
  final bool showActions;
  final VoidCallback onBack;
  final VoidCallback onOpenExternal;
  final VoidCallback onShare;
  final VoidCallback? onShowInfo;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        PlayerIconButton(
          tooltip: '返回',
          onPressed: onBack,
          child: const AppIcon(AppIconKind.back, color: Colors.white),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            softWrap: false,
            style: AppTypography.bodyMedium.copyWith(color: Colors.white),
          ),
        ),
        const SizedBox(width: 8),
        if (onShowInfo != null)
          PlayerIconButton(
            tooltip: '画面与解码信息',
            onPressed: onShowInfo!,
            child: const AppIcon(AppIconKind.info, color: Colors.white),
          ),
        if (showActions) ...[
          PlayerIconButton(
            tooltip: '外部打开',
            onPressed: onOpenExternal,
            child: const AppIcon(AppIconKind.externalOpen, color: Colors.white),
          ),
          PlayerIconButton(
            tooltip: '分享',
            onPressed: onShare,
            child: const AppIcon(AppIconKind.share, color: Colors.white),
          ),
        ],
      ],
    );
  }
}
