import 'package:flutter/material.dart';
import 'package:litedl/features/player/player_display_mode.dart';
import 'package:litedl/features/player/player_speed_menu.dart';
import 'package:litedl/features/player/player_status_views.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 全屏播放器底栏：播放/暂停、进度条、画质、倍速、锁定、横竖屏。
class PlayerBottomBar extends StatefulWidget {
  const PlayerBottomBar({
    super.key,
    required this.position,
    required this.duration,
    required this.isPlaying,
    required this.playbackSpeed,
    required this.rotated,
    required this.onPlayPause,
    required this.onSeek,
    required this.onSpeedSelected,
    required this.onToggleOrientation,
    required this.onLock,
    this.seekLoading = false,
    this.previewPositionMs,
    this.qualityLabel,
    this.onQualitySelected,
    this.displayMode = PlayerDisplayMode.contain,
    this.onDisplayModeSelected,
    this.onSubtitleSelected,
  });

  final Duration position;
  final Duration duration;
  final bool isPlaying;
  final double playbackSpeed;
  final bool rotated;
  final VoidCallback onPlayPause;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double> onSpeedSelected;
  final VoidCallback onToggleOrientation;
  final VoidCallback onLock;
  final bool seekLoading;

  /// 手势横向拖动中的预览位置（毫秒），为空时用真实进度。
  final double? previewPositionMs;

  /// 当前画质标签；为空时不展示画质入口（单码率或本地播放）。
  final String? qualityLabel;
  final VoidCallback? onQualitySelected;
  final PlayerDisplayMode displayMode;
  final ValueChanged<PlayerDisplayMode>? onDisplayModeSelected;
  final VoidCallback? onSubtitleSelected;

  @override
  State<PlayerBottomBar> createState() => _PlayerBottomBarState();
}

class _PlayerBottomBarState extends State<PlayerBottomBar> {
  double? _sliderDragMs;

  String _format(Duration d) => formatDuration(d.inMilliseconds / 1000.0);

  @override
  Widget build(BuildContext context) {
    final positionMs = _sliderDragMs ??
        widget.previewPositionMs ??
        widget.position.inMilliseconds.toDouble();
    final durationMs = widget.duration.inMilliseconds.toDouble();
    final progress =
        durationMs > 0 ? (positionMs / durationMs).clamp(0.0, 1.0) : 0.0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _playPauseButton(),
              const SizedBox(width: 4),
              Text(
                _format(Duration(milliseconds: positionMs.round())),
                style: AppTypography.tabular(
                  AppTypography.metaMedium.copyWith(color: Colors.white),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    activeTrackColor: Colors.white,
                    inactiveTrackColor: Colors.white30,
                    thumbColor: Colors.white,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 7),
                    overlayShape:
                        const RoundSliderOverlayShape(overlayRadius: 14),
                    overlayColor: Colors.white24,
                  ),
                  child: Slider(
                    value: progress,
                    onChanged: durationMs > 0
                        ? (v) => setState(() => _sliderDragMs = v * durationMs)
                        : null,
                    onChangeEnd: (v) {
                      if (durationMs <= 0) return;
                      widget.onSeek(
                        Duration(milliseconds: (v * durationMs).round()),
                      );
                      setState(() => _sliderDragMs = null);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _format(widget.duration),
                style: AppTypography.tabular(
                  AppTypography.metaMedium.copyWith(color: Colors.white70),
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
          Row(
            children: [
              if (widget.qualityLabel != null)
                Tooltip(
                  message: '画质',
                  child: TextButton(
                    onPressed: widget.onQualitySelected,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      minimumSize: const Size(44, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: Text(
                      '画质 ${widget.qualityLabel}',
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.bodyMedium.copyWith(
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              const Spacer(),
              if (widget.onSubtitleSelected != null)
                TextButton(
                  onPressed: widget.onSubtitleSelected,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(
                    '字幕',
                    maxLines: 1,
                    softWrap: false,
                    style: AppTypography.metaMedium.copyWith(color: Colors.white),
                  ),
                ),
              if (widget.onDisplayModeSelected != null)
                PlayerDisplayButton(
                  mode: widget.displayMode,
                  onSelected: widget.onDisplayModeSelected!,
                ),
              PlayerSpeedButton(
                speed: widget.playbackSpeed,
                onSelected: widget.onSpeedSelected,
              ),
              PlayerIconButton(
                tooltip: '锁定',
                onPressed: widget.onLock,
                child: const AppIcon(AppIconKind.lock, color: Colors.white),
              ),
              PlayerIconButton(
                tooltip: widget.rotated ? '竖屏' : '横屏',
                onPressed: widget.onToggleOrientation,
                child: AppIcon(
                  widget.rotated
                      ? AppIconKind.fullscreenExit
                      : AppIconKind.fullscreen,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _playPauseButton() {
    if (widget.seekLoading) {
      return const IconButton(
        onPressed: null,
        iconSize: 40,
        padding: EdgeInsets.all(4),
        constraints: BoxConstraints(minWidth: 44, minHeight: 44),
        tooltip: '加载中',
        icon: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            color: Colors.white,
            strokeWidth: 2.2,
          ),
        ),
      );
    }
    final playing = widget.isPlaying;
    return IconButton(
      onPressed: widget.onPlayPause,
      iconSize: 40,
      padding: const EdgeInsets.all(4),
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      style: IconButton.styleFrom(foregroundColor: Colors.white),
      icon: AppIcon(
        playing ? AppIconKind.pause : AppIconKind.play,
        size: 34,
        color: Colors.white,
      ),
      tooltip: playing ? '暂停' : '播放',
    );
  }
}
