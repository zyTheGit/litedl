import 'dart:async';

import 'package:flutter/material.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/player/player_bottom_bar.dart';
import 'package:litedl/features/player/player_device_controls.dart';
import 'package:litedl/features/player/player_display_mode.dart';
import 'package:litedl/features/player/player_file_actions.dart';
import 'package:litedl/features/player/player_media_info_sheet.dart';
import 'package:litedl/features/player/player_playback_controller.dart';
import 'package:litedl/features/player/player_quality_actions.dart';
import 'package:litedl/features/player/player_quality_menu.dart';
import 'package:litedl/features/player/player_seek_gesture.dart';
import 'package:litedl/features/player/player_status_views.dart';
import 'package:litedl/features/player/player_swipe_controller.dart';
import 'package:litedl/features/player/player_swipe_hud.dart';
import 'package:litedl/features/player/player_top_bar.dart';
import 'package:litedl/features/player/player_subtitles.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/features/player/subtitle_tracks_for_output.dart';
import 'package:litedl/shared/utils/screen_orientation_helper.dart';

/// 极简全屏内置播放器（沉浸式纯黑画布）。
///
/// 支持本地文件路径 / content:// URI 播放（Android Media3/ExoPlayer 底层）；
/// 点击画面 3 秒自动隐藏控制层；等宽数字时长；0.5x～2.0x 倍速；横竖屏切换；
/// 播放中屏幕常亮；横向滑动拖进度，左半屏纵向调亮度、右半屏纵向调音量；
/// 锁定后隐藏控件并禁用手势；多码率源支持画质切换与缓冲自适应降级；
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
    this.initialPlayer,
    this.onPlayerReleased,
    this.variants = const [],
    this.variantLoader,
    this.seekGracePeriod = const Duration(seconds: 4),
    this.minStallDuration = const Duration(milliseconds: 1500),
    this.sustainedStallDuration = const Duration(seconds: 6),
    this.downgradeCooldown = const Duration(seconds: 30),
    this.now,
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
  final PreviewPlayer? initialPlayer;
  final void Function(PreviewPlayer player)? onPlayerReleased;

  /// 已探测的多码率变体；≥2 档时底栏出现画质入口。
  final List<VideoVariant> variants;

  /// 延迟探测变体（网络试播未预先探测时使用）；>=2 档才展示画质入口。
  final Future<List<VideoVariant>> Function()? variantLoader;
  final Duration seekGracePeriod;
  final Duration minStallDuration;
  final Duration sustainedStallDuration;
  final Duration downgradeCooldown;
  final Duration Function()? now;

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  late final PlayerPlaybackController _controller;
  late final PlayerSwipeController _swipe;
  final PlayerDeviceControls _device = PlayerDeviceControls();
  Timer? _hideTimer;
  Timer? _lockHideTimer;
  bool _controlsVisible = true;
  bool _rotated = false;
  bool _locked = false;
  bool _lockIconVisible = false;
  late final PlayerSubtitleController _subtitles;
  double? _dragPositionMs;
  PlayerDisplayMode _displayMode = PlayerDisplayMode.contain;

  @override
  void initState() {
    super.initState();
    _subtitles = PlayerSubtitleController(
      tracks: subtitleTracksForOutput(widget.downloadsController, widget.source),
      headers: widget.headers,
    );
    _controller = PlayerPlaybackController(
      builder: widget.previewBuilder ?? buildPreviewPlayer,
      target: _resolveTarget(),
      headers: widget.headers,
      device: _device,
      initialPlayer: widget.initialPlayer,
      onPlayerReleased: widget.onPlayerReleased,
      variants: widget.variants,
      variantLoader: widget.variantLoader,
      seekGracePeriod: widget.seekGracePeriod,
      minStallDuration: widget.minStallDuration,
      sustainedStallDuration: widget.sustainedStallDuration,
      downgradeCooldown: widget.downgradeCooldown,
      now: widget.now,
    );
    _controller.addListener(_onControllerChanged);
    _swipe = PlayerSwipeController(
      device: _device,
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    _enterFullscreen();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initWithGuard());
  }

  PlayerTarget _resolveTarget() {
    final useNetwork = widget.isNetwork ||
        widget.source.startsWith('http://') ||
        widget.source.startsWith('https://');
    return useNetwork ? NetworkTarget(widget.source) : LocalTarget(widget.source);
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }
  Future<void> _retry() async { await _controller.retry(); _scheduleAutoHide(); }

  Future<void> _initWithGuard() async {
    await _controller.start(position: widget.initialPosition);
    if (!mounted) return;
    final value = _controller.state.value;
    if (widget.autoLandscape && value.aspectRatio > 1.0 && !_rotated) {
      await _setLandscape(true);
    } else {
      setState(() {});
    }
    // 进入播放器即播放：资源已就绪，不再要求用户二次点击。
    if (value.initialized) {
      await _controller.play();
    }
    _scheduleAutoHide();
  }

  void _enterFullscreen() => ScreenOrientationHelper.enterImmersive();

  Future<void> _setLandscape(bool landscape) async {
    if (!mounted) return;
    setState(() => _rotated = landscape);
    await ScreenOrientationHelper.setLandscape(landscape);
  }
  Future<void> _toggleOrientation() => _setLandscape(!_rotated);

  @override
  void dispose() {
    _hideTimer?.cancel();
    _lockHideTimer?.cancel();
    _swipe.dispose();
    _subtitles.dispose();
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    unawaited(_device.clearBrightnessOverride());
    ScreenOrientationHelper.exitImmersiveToPortrait();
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

  void _lock() {
    _hideTimer?.cancel();
    setState(() {
      _locked = true;
      _controlsVisible = false;
      _lockIconVisible = true;
    });
    _scheduleLockIconHide();
  }

  void _scheduleLockIconHide() {
    _lockHideTimer?.cancel();
    _lockHideTimer = Timer(const Duration(seconds: 1), () {
      if (mounted && _locked && _lockIconVisible) {
        setState(() => _lockIconVisible = false);
      }
    });
  }

  void _toggleLockIcon() {
    if (!_locked) return;
    setState(() => _lockIconVisible = !_lockIconVisible);
    if (_lockIconVisible) {
      _scheduleLockIconHide();
    } else {
      _lockHideTimer?.cancel();
    }
  }

  void _unlock() {
    _lockHideTimer?.cancel();
    setState(() {
      _locked = false;
      _lockIconVisible = false;
      _controlsVisible = true;
    });
    _scheduleAutoHide();
  }

  double get _screenHeight => MediaQuery.sizeOf(context).height;

  void _beginVerticalSwipe(bool leftHalf) {
    _hideTimer?.cancel();
    unawaited(_swipe.begin(leftHalf, _screenHeight));
  }

  void _updateVerticalSwipe(double dy, bool leftHalf) {
    _swipe.update(dy, _screenHeight);
  }

  void _endVerticalSwipe() {
    _swipe.end();
    _scheduleAutoHide();
  }

  Future<void> _openQualityMenu() async {
    _hideTimer?.cancel();
    await showQualitySelection(context, _controller);
    if (mounted) _scheduleAutoHide();
  }

  Future<void> _openSubtitles() async {
    await showPlayerSubtitleMenu(context, _subtitles);
    if (!mounted) return;
    if (_subtitles.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_subtitles.error!)),
      );
    }
    _scheduleAutoHide();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: ValueListenableBuilder<PreviewPlayerValue>(
        valueListenable: _controller.state,
        builder: (context, value, _) {
          return PlayerSwipeSeekLayer(
            gestureKey: const Key('playerTapArea'),
            position: value.position,
            duration: value.duration,
            enabled:
                !_locked && value.initialized && value.duration > Duration.zero,
            onTap: _locked ? _toggleLockIcon : _toggleControls,
            onDoubleTapZone: _locked ? null : _controller.handleDoubleTapZone,
            onLongPressSpeed: _locked ? null : _controller.setLongPressBoost,
            onPreviewMsChanged: (ms) {
              setState(() => _dragPositionMs = ms);
              if (ms != null) {
                _hideTimer?.cancel();
              } else {
                _scheduleAutoHide();
              }
            },
            onSeekCommit: (pos) {
              _controller.seekTo(pos);
              setState(() => _dragPositionMs = null);
              _scheduleAutoHide();
            },
            onVerticalDragStart: _locked ? null : _beginVerticalSwipe,
            onVerticalDragUpdate: _locked ? null : _updateVerticalSwipe,
            onVerticalDragEnd: _locked ? null : _endVerticalSwipe,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (value.initialized)
                  Positioned.fill(
                    child: _controller.buildView(
                      fit: _displayMode.fit,
                      aspectRatioOverride: _displayMode.aspectRatio,
                    ),
                  )
                else
                  const PlayerLoadingView(),
                if (value.initialized)
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: _subtitles,
                      builder: (_, _) => SubtitleCaption(
                        cue: _subtitles.cueAt(value.position),
                      ),
                    ),
                  ),
                if (!_controlsVisible && !_locked && value.initialized && _controller.seekLoading)
                  const PlayerBottomLeftLoading(),
                if (value.initialized && !_locked)
                  AnimatedOpacity(
                    key: const Key('playerControlsOverlay'),
                    duration: const Duration(milliseconds: 180),
                    opacity: _controlsVisible ? 1 : 0,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const PlayerGradientScrim(),
                        SafeArea(child: _buildOverlay(value)),
                      ],
                    ),
                  ),
                if (_swipe.state.visible)
                  Center(
                    child: PlayerSwipeHud(
                      kind: _swipe.state.kind,
                      value: _swipe.state.value,
                    ),
                  ),
                if (_controller.qualityHint != null)
                  Positioned(
                    left: 16,
                    right: 16,
                    top: 76,
                    child: Center(
                      child: PlayerQualityHint(text: _controller.qualityHint!),
                    ),
                  ),
                if (_locked && _lockIconVisible)
                  PlayerLockOverlay(onUnlock: _unlock),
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

  Widget _buildOverlay(PreviewPlayerValue value) {
    return Column(
      children: [
        PlayerTopBar(
          title: widget.title,
          showActions: widget.onOpenExternal != null ||
              widget.onShareFile != null ||
              widget.downloadsController != null,
          onBack: () => Navigator.of(context).maybePop(),
          onOpenExternal: () async {
            await _controller.pause();
            if (!mounted) return;
            await openPlayerFileExternally(
              context: context,
              source: widget.source,
              controller: widget.downloadsController,
              onOpenExternal: widget.onOpenExternal,
            );
          },
          onShare: () => sharePlayerFile(
            context: context,
            source: widget.source,
            controller: widget.downloadsController,
            onShareFile: widget.onShareFile,
          ),
          onShowInfo: () => showPlayerMediaInfoSheet(
            context,
            width: value.videoWidth,
            height: value.videoHeight,
            aspectRatio: value.aspectRatio,
            codec: codecForOutput(widget.downloadsController, widget.source),
          ),
        ),
        const Spacer(),
        PlayerBottomBar(
          position: value.position,
          duration: value.duration,
          isPlaying: value.isPlaying,
          seekLoading: _controller.seekLoading,
          playbackSpeed: value.playbackSpeed,
          rotated: _rotated,
          previewPositionMs: _dragPositionMs,
          qualityLabel: _controller.hasQualityOptions
              ? _controller.currentQuality!.label
              : null,
          onQualitySelected: _openQualityMenu,
          displayMode: _displayMode,
          onDisplayModeSelected: (m) {
            setState(() => _displayMode = m);
            _scheduleAutoHide();
          },
          onSubtitleSelected: _openSubtitles,
          onPlayPause: () =>
              value.isPlaying ? _controller.pause() : _controller.play(),
          onSeek: (pos) {
            _controller.seekTo(pos);
            setState(() => _dragPositionMs = null);
          },
          onSpeedSelected: _controller.setSpeed,
          onToggleOrientation: _toggleOrientation,
          onLock: _lock,
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}
