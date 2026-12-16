import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 全屏播放器图标按钮（44×44 热区）。
class PlayerIconButton extends StatelessWidget {
  const PlayerIconButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    required this.child,
  });

  final String tooltip;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: child,
      padding: const EdgeInsets.all(10),
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      color: Colors.white,
    );
  }
}

/// 控制层上下渐变遮罩：保证白色图标与控件在亮画面上可读。
class PlayerGradientScrim extends StatelessWidget {
  const PlayerGradientScrim({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: 0.62),
              Colors.transparent,
              Colors.transparent,
              Colors.black.withValues(alpha: 0.62),
            ],
            stops: const [0, 0.28, 0.68, 1],
          ),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// 全屏播放器加载占位。
class PlayerLoadingView extends StatelessWidget {
  const PlayerLoadingView({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: SizedBox(
        width: 36,
        height: 36,
        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
      ),
    );
  }
}

/// 内嵌试播加载/出错占位（固定高度、圆角浅底）。
class PlayerPreviewPlaceholder extends StatelessWidget {
  const PlayerPreviewPlaceholder({
    super.key,
    required this.height,
    required this.child,
  });

  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.appColors.bgSecondary,
        borderRadius: BorderRadius.circular(6),
      ),
      padding: const EdgeInsets.all(16),
      child: child,
    );
  }
}

/// 全屏播放器错误与重试视图。
class PlayerErrorView extends StatelessWidget {
  const PlayerErrorView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppIcon(AppIconKind.retry, size: 36, color: Colors.white54),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodyMedium.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 44,
              child: FilledButton(
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  foregroundColor: colors.onAccent,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                child: const Text('重试', maxLines: 1, softWrap: false),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 全屏播放器控制栏隐藏时的左下角缓冲/拖拽加载指示器。
class PlayerBottomLeftLoading extends StatelessWidget {
  const PlayerBottomLeftLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 14, bottom: 14),
          child: IgnorePointer(
            child: Tooltip(
              message: '加载中',
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  color: Color(0x88000000),
                  shape: BoxShape.circle,
                ),
                child: const Padding(
                  padding: EdgeInsets.all(10),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.2,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 锁屏叠层：左右两侧各放置一个解锁按钮，方便单手操作。
class PlayerLockOverlay extends StatelessWidget {
  const PlayerLockOverlay({super.key, required this.onUnlock});

  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        _sideButton(left: 16, key: const Key('playerUnlockLeft')),
        _sideButton(right: 16, key: const Key('playerUnlockRight')),
      ],
    );
  }

  Widget _sideButton({double? left, double? right, required Key key}) {
    return Positioned(
      left: left,
      right: right,
      top: 0,
      bottom: 0,
      child: Center(
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: Color(0x7A000000),
            shape: BoxShape.circle,
          ),
          child: PlayerIconButton(
            key: key,
            tooltip: '解锁',
            onPressed: onUnlock,
            child: const AppIcon(AppIconKind.unlock, color: Colors.white),
          ),
        ),
      ),
    );
  }
}
