import 'dart:async';

import 'package:flutter/material.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/player/player_device_controls.dart';
import 'package:litedl/features/player/player_seek_gesture.dart';
import 'package:litedl/features/player/player_status_views.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/features/player/video_player_page.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 可复用在线试播组件（供嗅探预览弹窗等场景使用）。
///
/// 底层使用 [PreviewPlayer]（生产为官方 video_player 网络源，可透传
/// `Referer / Cookie / User-Agent` 防盗链请求头）；`dispose()` 时立即释放连接。
/// 支持通过 [builder] 注入 controller 工厂以进行无原生依赖的 Widget 测试。
class InlineVideoPreview extends StatefulWidget {
  const InlineVideoPreview({
    super.key,
    required this.url,
    this.title = '',
    this.headers = const {},
    this.builder,
    this.autoplay = false,
    this.enableFullscreen = true,
    this.placeholderHeight = 220,
    this.variantLoader,
  });

  final String url;
  final String title;
  final Map<String, String> headers;

  /// 测试注入用播放器构建器；为空使用官方 video_player。
  final PreviewPlayerBuilder? builder;

  /// 首次加载成功后是否自动播放。
  final bool autoplay;

  /// 是否显示全屏按钮（打开全屏网络播放器）。
  final bool enableFullscreen;

  /// 加载/出错时占位高度。
  final double placeholderHeight;

  /// 全屏播放时延迟探测多码率变体（嗅探多码率源时注入）。
  final Future<List<VideoVariant>> Function()? variantLoader;

  @override
  State<InlineVideoPreview> createState() => _InlineVideoPreviewState();
}

class _InlineVideoPreviewState extends State<InlineVideoPreview> {
  late PreviewPlayer _player;
  final PlayerDeviceControls _device = PlayerDeviceControls();
  Animation<double>? _routeAnim;
  bool _initStarted = false;
  bool _closing = false;
  bool _inFullscreen = false;
  bool _muted = false;
  bool _keepScreenOn = false;
  double? _dragPositionMs;
  bool _seekPending = false;
  Timer? _seekFeedbackTimer;

  @override
  void initState() {
    super.initState();
    _createPlayer();
  }

  /// 内嵌试播播放中也保持屏幕常亮，暂停/关闭即释放。
  void _syncKeepScreenOn() {
    final playing = _player.state.value.isPlaying;
    if (playing == _keepScreenOn) return;
    _keepScreenOn = playing;
    unawaited(_device.setKeepScreenOn(playing));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextAnim = ModalRoute.of(context)?.animation;
    if (!identical(nextAnim, _routeAnim)) {
      _routeAnim?.removeStatusListener(_onRouteAnimStatus);
      _routeAnim = nextAnim;
      _routeAnim?.addStatusListener(_onRouteAnimStatus);
    }
    if (_routeAnim == null || _routeAnim!.status == AnimationStatus.completed) {
      _startInitOnce();
    }
  }

  void _onRouteAnimStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_closing) {
      _startInitOnce();
    } else if (status == AnimationStatus.reverse ||
        status == AnimationStatus.dismissed) {
      if (_closing) return;
      _closing = true;
      unawaited(_player.pause());
      if (mounted) setState(() {});
    }
  }

  void _startInitOnce() {
    if (_initStarted || _closing) return;
    _initStarted = true;
    unawaited(_init());
  }

  void _createPlayer() {
    _player = (widget.builder ?? buildPreviewPlayer)(
      NetworkTarget(widget.url),
      headers: widget.headers,
    );
    _keepScreenOn = false;
    _player.state.addListener(_syncKeepScreenOn);
  }

  Future<void> _init() async {
    final player = _player;
    try {
      await player.initialize();
      if (!mounted || _closing || !identical(player, _player)) return;
      if (widget.autoplay) {
        await player.play();
      }
      setState(() {});
    } on Object {
      // 错误经 state 呈现
    }
  }

  Future<void> _retry() async {
    if (_closing) return;
    _player.state.removeListener(_syncKeepScreenOn);
    await _player.dispose();
    if (!mounted || _closing) return;
    _initStarted = true;
    setState(_createPlayer);
    await _init();
  }

  @override
  void dispose() {
    _routeAnim?.removeStatusListener(_onRouteAnimStatus);
    _routeAnim = null;
    _closing = true;
    _seekFeedbackTimer?.cancel();
    _player.state.removeListener(_syncKeepScreenOn);
    if (!_inFullscreen) unawaited(_player.dispose());
    unawaited(_device.setKeepScreenOn(false));
    super.dispose();
  }

  void _togglePlay(PreviewPlayerValue value) {
    if (value.isPlaying) {
      _player.pause();
    } else {
      _player.play();
    }
  }

  void _toggleMute(PreviewPlayerValue value) {
    setState(() {
      _muted = !_muted;
      _player.setVolume(_muted ? 0 : 1);
    });
  }

  void _seekTo(Duration position) {
    _seekFeedbackTimer?.cancel();
    setState(() => _seekPending = true);
    unawaited(_player.seekTo(position));
    _seekFeedbackTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted || _closing) return;
      if (_player.state.value.isBuffering) {
        _seekFeedbackTimer = Timer.periodic(
          const Duration(milliseconds: 250),
          (timer) {
            if (!mounted || _closing) {
              timer.cancel();
            } else if (!_player.state.value.isBuffering) {
              timer.cancel();
              setState(() => _seekPending = false);
            }
          },
        );
        return;
      }
      setState(() => _seekPending = false);
    });
  }

  Future<void> _openFullscreen() async {
    final startPos = _player.state.value.position;
    final handoff =
        _player.state.value.initialized && !_player.state.value.hasError;
    await _player.pause();
    if (!mounted) return;
    if (handoff) {
      _player.state.removeListener(_syncKeepScreenOn);
      setState(() => _inFullscreen = true);
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerPage(
          source: widget.url,
          title: widget.title.isNotEmpty ? widget.title : '在线试播',
          headers: widget.headers,
          isNetwork: true,
          initialPosition: startPos,
          autoLandscape: true,
          previewBuilder: widget.builder,
          initialPlayer: handoff ? _player : null,
          onPlayerReleased: handoff ? _onFullscreenPlayerReleased : null,
          variantLoader: widget.variantLoader,
        ),
      ),
    );
  }

  void _onFullscreenPlayerReleased(PreviewPlayer returned) {
    if (!mounted || _closing) {
      unawaited(returned.dispose());
      return;
    }
    // dispose() 阶段处于 finalizeTree 锁树期间，延后到本帧结束后再恢复视图与暂停。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _closing) {
        unawaited(returned.dispose());
        return;
      }
      _player = returned;
      unawaited(_player.pause());
      if (_muted) unawaited(_player.setVolume(0));
      _player.state.addListener(_syncKeepScreenOn);
      setState(() => _inFullscreen = false);
    });
  }

  String _format(Duration d) => formatDuration(d.inMilliseconds / 1000.0);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PreviewPlayerValue>(
      valueListenable: _player.state,
      builder: (context, value, _) {
        final colors = context.appColors;
        if (value.hasError) {
          return PlayerPreviewPlaceholder(
            height: widget.placeholderHeight,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(AppIconKind.retry, size: 30, color: colors.textMuted),
                const SizedBox(height: 10),
                Text(
                  '试播失败：${value.error}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppTypography.meta.copyWith(color: colors.textMuted),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 40,
                  child: FilledButton(
                    onPressed: _retry,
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
          );
        }
        if (!value.initialized) {
          return PlayerPreviewPlaceholder(
            height: widget.placeholderHeight,
            child: const SizedBox(
              width: 30,
              height: 30,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          );
        }

        final positionMs =
            _dragPositionMs ?? value.position.inMilliseconds.toDouble();
        final durationMs = value.duration.inMilliseconds.toDouble();
        final sliderRatio = durationMs > 0
            ? (positionMs / durationMs).clamp(0.0, 1.0)
            : 0.0;
        final seekLoading = _seekPending || value.isBuffering;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  color: const Color(0xFF000000),
                  child: PlayerSwipeSeekLayer(
                    gestureKey: const Key('previewSwipeSeekArea'),
                    position: value.position,
                    duration: value.duration,
                    enabled: value.duration > Duration.zero,
                    onTap: () => _togglePlay(value),
                    onPreviewMsChanged: (ms) =>
                        setState(() => _dragPositionMs = ms),
                    onSeekCommit: (pos) {
                      _seekTo(pos);
                      setState(() => _dragPositionMs = null);
                    },
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: (_closing || _inFullscreen)
                              ? const ColoredBox(color: Color(0xFF000000))
                              : _player.buildView(),
                        ),
                        if (value.isBuffering)
                          Positioned(
                            top: 10,
                            right: 10,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: const BoxDecoration(
                                  color: Color(0x99000000),
                                  shape: BoxShape.circle,
                                ),
                                child: const Padding(
                                  padding: EdgeInsets.all(8),
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (!value.isPlaying && !value.isBuffering)
                          Container(
                            width: 52,
                            height: 52,
                            decoration: const BoxDecoration(
                              color: Color(0x66000000),
                              shape: BoxShape.circle,
                            ),
                            padding: const EdgeInsets.all(12),
                            child: const AppIcon(
                              AppIconKind.play,
                              size: 28,
                              color: Colors.white,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton(
                  tooltip: seekLoading
                      ? '加载中'
                      : value.isPlaying
                      ? '暂停'
                      : '播放',
                  onPressed: seekLoading
                      ? null
                      : () => _togglePlay(value),
                  iconSize: 30,
                  padding: const EdgeInsets.all(6),
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  icon: seekLoading
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.textMuted,
                          ),
                        )
                      : AppIcon(
                          value.isPlaying
                              ? AppIconKind.pause
                              : AppIconKind.play,
                          size: 26,
                          color: colors.textPrimary,
                        ),
                ),
                const SizedBox(width: 2),
                Text(
                  _format(Duration(milliseconds: positionMs.round())),
                  style: AppTypography.tabular(
                    AppTypography.metaMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      activeTrackColor: colors.accent,
                      inactiveTrackColor: colors.bgSecondary,
                      thumbColor: colors.accent,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 12,
                      ),
                    ),
                    child: Slider(
                      value: sliderRatio,
                      onChanged: durationMs > 0
                          ? (v) {
                              _dragPositionMs = durationMs * v;
                              _seekTo(value.duration * v);
                            }
                          : null,
                    ),
                  ),
                ),
                Text(
                  _format(value.duration),
                  style: AppTypography.tabular(
                    AppTypography.metaMedium.copyWith(color: colors.textMuted),
                  ),
                ),
                const SizedBox(width: 2),
                IconButton(
                  tooltip: _muted ? '取消静音' : '静音',
                  onPressed: () => _toggleMute(value),
                  iconSize: 30,
                  padding: const EdgeInsets.all(6),
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  icon: AppIcon(
                    _muted ? AppIconKind.volumeOff : AppIconKind.volumeOn,
                    size: 24,
                    color: colors.textMuted,
                  ),
                ),
                if (widget.enableFullscreen)
                  IconButton(
                    tooltip: '全屏播放',
                    onPressed: _openFullscreen,
                    iconSize: 24,
                    padding: const EdgeInsets.all(6),
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    icon: AppIcon(
                      AppIconKind.fullscreen,
                      size: 22,
                      color: colors.textMuted,
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
