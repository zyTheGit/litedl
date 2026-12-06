import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/player/player_seek_gesture.dart';
import 'package:litedl/features/player/player_status_views.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 极简全屏内置播放器（沉浸式纯黑画布）。
///
/// 支持本地文件路径 / content:// URI 播放（Android Media3/ExoPlayer 底层）；
/// 点击画面 3 秒自动隐藏控制层；等宽数字时长；0.5x～2.0x 倍速；横竖屏切换；
/// 顶部返回 / 外部打开 / 分享。退出时恢复系统栏与竖屏。
class VideoPlayerPage extends StatefulWidget {
  const VideoPlayerPage({
    super.key,
    required this.source,
    this.title = '',
    this.headers = const {},
    this.isNetwork = false,
    this.initialPosition,
    this.autoLandscape = false,
    this.downloadsController,
    this.onOpenExternal,
    this.onShareFile,
    this.previewBuilder,
  });

  /// 本地文件路径、content:// URI 或网络媒体流地址。
  final String source;

  /// 顶部展示的视频名称。
  final String title;

  /// 播放网络流时透传的请求头（如 `Referer / Cookie / User-Agent`）。
  final Map<String, String> headers;

  /// 显式指定走网络源（否则仅按 `http://` / `https://` 前缀识别）。
  final bool isNetwork;

  /// 进入全屏时的初始起播进度。
  final Duration? initialPosition;

  /// 进入全屏后若视频为横屏画幅（宽 > 高），自动切换横屏。
  final bool autoLandscape;

  /// 用于「外部打开 / 分享」入口（[onOpenExternal]/[onShareFile] 优先，
  /// 否则回退到 [downloadsController]；两者皆空则隐藏对应按钮）。
  final DownloadsController? downloadsController;

  final Future<void> Function()? onOpenExternal;
  final Future<void> Function()? onShareFile;

  /// 测试注入用播放器构建器；为空使用官方 video_player。
  final PreviewPlayerBuilder? previewBuilder;

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  static const _speeds = [0.5, 1.0, 1.25, 1.5, 2.0];

  late PreviewPlayer _player;
  Timer? _hideTimer;
  bool _controlsVisible = true;
  bool _rotated = false;
  double? _dragPositionMs;

  @override
  void initState() {
    super.initState();
    _createPlayer();
    _enterFullscreen();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initWithGuard());
  }

  void _createPlayer() {
    final useNetwork = widget.isNetwork ||
        widget.source.startsWith('http://') ||
        widget.source.startsWith('https://');
    _player = (widget.previewBuilder ?? buildPreviewPlayer)(
      useNetwork ? NetworkTarget(widget.source) : LocalTarget(widget.source),
      headers: widget.headers,
    );
  }

  Future<void> _initWithGuard() async {
    final player = _player;
    try {
      await player.initialize();
      if (!mounted || identical(player, _player) == false) return;
      final start = widget.initialPosition;
      if (start != null && start > Duration.zero) {
        await player.seekTo(start);
      }
      if (widget.autoLandscape &&
          player.state.value.aspectRatio > 1.0 &&
          !_rotated) {
        await _setLandscape(true);
      } else {
        setState(() {});
      }
      // 进入播放器即播放：资源已就绪，不再要求用户二次点击。
      await player.play();
    } on Object {
      // 错误经 state 呈现
    }
    _scheduleAutoHide();
  }

  Future<void> _retry() async {
    await _player.dispose();
    if (!mounted) return;
    setState(_createPlayer);
    await _initWithGuard();
  }

  void _enterFullscreen() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  Future<void> _setLandscape(bool landscape) async {
    if (!mounted) return;
    setState(() => _rotated = landscape);
    if (landscape) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
    }
  }

  Future<void> _toggleOrientation() => _setLandscape(!_rotated);

  @override
  void dispose() {
    _hideTimer?.cancel();
    _player.dispose();
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _scheduleAutoHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _controlsVisible) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) {
      _scheduleAutoHide();
    } else {
      _hideTimer?.cancel();
    }
  }

  Future<void> _openExternal() async {
    final fn = widget.onOpenExternal;
    if (fn != null) {
      try {
        await fn();
      } catch (_) {}
      return;
    }
    final controller = widget.downloadsController;
    if (controller == null) return;
    try {
      await controller.openExternalPlayer(widget.source);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('未检测到可用的外部播放器')),
        );
      }
    }
  }

  Future<void> _share() async {
    final fn = widget.onShareFile;
    if (fn != null) {
      try {
        await fn();
      } catch (_) {}
      return;
    }
    final controller = widget.downloadsController;
    if (controller == null) return;
    try {
      await controller.shareFile(widget.source);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('分享失败')),
        );
      }
    }
  }

  String _format(Duration d) => formatDuration(d.inMilliseconds / 1000.0);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: ValueListenableBuilder<PreviewPlayerValue>(
        valueListenable: _player.state,
        builder: (context, value, _) {
          return PlayerSwipeSeekLayer(
            gestureKey: const Key('playerTapArea'),
            position: value.position,
            duration: value.duration,
            enabled: value.initialized && value.duration > Duration.zero,
            onTap: _toggleControls,
            onPreviewMsChanged: (ms) {
              setState(() => _dragPositionMs = ms);
              if (ms != null) {
                _hideTimer?.cancel();
              } else {
                _scheduleAutoHide();
              }
            },
            onSeekCommit: (pos) {
              _player.seekTo(pos);
              setState(() => _dragPositionMs = null);
              _scheduleAutoHide();
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (value.initialized)
                  Positioned.fill(child: _player.buildView())
                else
                  const PlayerLoadingView(),
                if (value.initialized)
                  AnimatedOpacity(
                    key: const Key('playerControlsOverlay'),
                    duration: const Duration(milliseconds: 180),
                    opacity: _controlsVisible ? 1 : 0,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _buildGradient(),
                        SafeArea(child: _buildOverlay(value)),
                      ],
                    ),
                  ),
                if (value.hasError)
                  Positioned.fill(
                    child: PlayerErrorView(
                      message: value.error ?? '播放失败',
                      onRetry: _retry,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildGradient() {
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

  Widget _buildOverlay(PreviewPlayerValue value) {
    return Column(
      children: [
        _topBar(),
        const Spacer(),
        _bottomBar(value),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _topBar() {
    return Row(
      children: [
        PlayerIconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          child: const AppIcon(AppIconKind.back, color: Colors.white),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            softWrap: false,
            style: AppTypography.bodyMedium.copyWith(color: Colors.white),
          ),
        ),
        const SizedBox(width: 8),
        if (widget.onOpenExternal != null ||
            widget.onShareFile != null ||
            widget.downloadsController != null) ...[
          PlayerIconButton(
            tooltip: '外部打开',
            onPressed: _openExternal,
            child: const AppIcon(AppIconKind.externalOpen, color: Colors.white),
          ),
          PlayerIconButton(
            tooltip: '分享',
            onPressed: _share,
            child: const AppIcon(AppIconKind.share, color: Colors.white),
          ),
        ],
      ],
    );
  }

  Widget _bottomBar(PreviewPlayerValue value) {
    final positionMs = _dragPositionMs ??
        value.position.inMilliseconds.toDouble();
    final durationMs = value.duration.inMilliseconds.toDouble();
    final progress = durationMs > 0 ? (positionMs / durationMs).clamp(0.0, 1.0) : 0.0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          _playPauseButton(value),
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
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 7,
                ),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                overlayColor: Colors.white24,
              ),
              child: Slider(
                value: progress,
                onChanged: durationMs > 0
                    ? (v) => setState(() => _dragPositionMs = v * durationMs)
                    : null,
                onChangeEnd: (v) {
                  if (durationMs <= 0) return;
                  _player.seekTo(Duration(milliseconds: (v * durationMs).round()));
                  _dragPositionMs = null;
                },
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            _format(value.duration),
            style: AppTypography.tabular(
              AppTypography.metaMedium.copyWith(color: Colors.white70),
            ),
          ),
          const SizedBox(width: 4),
          _speedButton(value),
          PlayerIconButton(
            tooltip: _rotated ? '竖屏' : '横屏',
            onPressed: _toggleOrientation,
            child: AppIcon(
              _rotated ? AppIconKind.fullscreenExit : AppIconKind.fullscreen,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _playPauseButton(PreviewPlayerValue value) {
    final playing = value.isPlaying;
    return IconButton(
      onPressed: () {
        if (playing) {
          _player.pause();
        } else {
          _player.play();
        }
      },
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

  Widget _speedButton(PreviewPlayerValue value) {
    return PopupMenuButton<double>(
      tooltip: '倍速',
      color: const Color(0xFF1A1E24),
      icon: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          _speedLabel(value.playbackSpeed),
          maxLines: 1,
          softWrap: false,
          style: AppTypography.bodyMedium.copyWith(color: Colors.white),
        ),
      ),
      onSelected: (speed) => _player.setPlaybackSpeed(speed),
      itemBuilder: (context) => _speeds.map((speed) {
        return PopupMenuItem<double>(
          height: 44,
          value: speed,
          child: Text(
            _speedLabel(speed),
            style: AppTypography.body.copyWith(
              color: speed == value.playbackSpeed
                  ? context.appColors.accent
                  : Colors.white,
            ),
          ),
        );
      }).toList(),
    );
  }

  String _speedLabel(double speed) {
    final text = speed.toStringAsFixed(2);
    final trimmed = text.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    return '${trimmed}x';
  }
}