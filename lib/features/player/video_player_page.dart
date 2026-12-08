import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/player/player_bottom_bar.dart';
import 'package:litedl/features/player/player_device_controls.dart';
import 'package:litedl/features/player/player_seek_gesture.dart';
import 'package:litedl/features/player/player_status_views.dart';
import 'package:litedl/features/player/player_swipe_hud.dart';
import 'package:litedl/features/player/player_top_bar.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 极简全屏内置播放器（沉浸式纯黑画布）。
///
/// 支持本地文件路径 / content:// URI 播放（Android Media3/ExoPlayer 底层）；
/// 点击画面 3 秒自动隐藏控制层；等宽数字时长；0.5x～2.0x 倍速；横竖屏切换；
/// 播放中屏幕常亮；横向滑动拖进度，左半屏纵向调亮度、右半屏纵向调音量；
/// 锁定后隐藏控件并禁用手势；顶部返回 / 外部打开 / 分享。退出时恢复系统栏与竖屏。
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
  late PreviewPlayer _player;
  final PlayerDeviceControls _device = PlayerDeviceControls();
  Timer? _hideTimer;
  Timer? _hudTimer;
  bool _controlsVisible = true;
  bool _rotated = false;
  bool _locked = false;
  double? _dragPositionMs;

  PlayerSwipeDimmerKind _hudKind = PlayerSwipeDimmerKind.brightness;
  bool _hudVisible = false;
  double _swipeValue = -1;
  double _swipePendingDy = 0;
  bool _swipeWanted = false;
  bool _keepScreenOn = false;

  @override
  void initState() {
    super.initState();
    _createPlayer();
    _player.state.addListener(_syncKeepScreenOn);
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
    _keepScreenOn = false;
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
    _player.state.removeListener(_syncKeepScreenOn);
    await _player.dispose();
    if (!mounted) return;
    setState(_createPlayer);
    _player.state.addListener(_syncKeepScreenOn);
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
    _hudTimer?.cancel();
    _player.state.removeListener(_syncKeepScreenOn);
    _player.dispose();
    unawaited(_device.clearBrightnessOverride());
    unawaited(_device.setKeepScreenOn(false));
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  /// 播放中保持屏幕常亮，暂停或退出即释放。
  void _syncKeepScreenOn() {
    final playing = _player.state.value.isPlaying;
    if (playing == _keepScreenOn) return;
    _keepScreenOn = playing;
    unawaited(_device.setKeepScreenOn(playing));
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
    });
  }

  void _unlock() {
    setState(() {
      _locked = false;
      _controlsVisible = true;
    });
    _scheduleAutoHide();
  }

  double get _screenHeight => MediaQuery.sizeOf(context).height;

  Future<void> _beginVerticalSwipe(bool leftHalf) async {
    final kind = leftHalf
        ? PlayerSwipeDimmerKind.brightness
        : PlayerSwipeDimmerKind.volume;
    _hideTimer?.cancel();
    _swipeWanted = true;
    _hudKind = kind;
    _swipeValue = -1;
    _swipePendingDy = 0;
    final value = leftHalf
        ? await _device.getBrightness()
        : await _device.getVolume();
    if (!mounted || !_swipeWanted || _hudKind != kind) return;
    final pending = _swipePendingDy;
    _swipePendingDy = 0;
    final next = (value - pending / _screenHeight).clamp(0.0, 1.0).toDouble();
    _swipeValue = next;
    _applySwipe(next);
    setState(() => _hudVisible = true);
  }

  void _updateVerticalSwipe(double dy, bool leftHalf) {
    if (!_swipeWanted) return;
    if (_swipeValue < 0) {
      _swipePendingDy += dy;
      return;
    }
    final next = (_swipeValue - dy / _screenHeight).clamp(0.0, 1.0).toDouble();
    if (next == _swipeValue) return;
    _swipeValue = next;
    _applySwipe(next);
    setState(() {});
  }

  void _applySwipe(double value) {
    if (_hudKind == PlayerSwipeDimmerKind.brightness) {
      unawaited(_device.setBrightness(value));
    } else {
      unawaited(_device.setVolume(value));
    }
  }

  void _endVerticalSwipe() {
    if (!_swipeWanted) return;
    _swipeWanted = false;
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) setState(() => _hudVisible = false);
    });
    _scheduleAutoHide();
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
            enabled:
                !_locked && value.initialized && value.duration > Duration.zero,
            onTap: _locked ? null : _toggleControls,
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
            onVerticalDragStart: _locked ? null : _beginVerticalSwipe,
            onVerticalDragUpdate: _locked ? null : _updateVerticalSwipe,
            onVerticalDragEnd: _locked ? null : _endVerticalSwipe,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (value.initialized)
                  Positioned.fill(child: _player.buildView())
                else
                  const PlayerLoadingView(),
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
                if (_hudVisible)
                  Center(
                    child: PlayerSwipeHud(kind: _hudKind, value: _swipeValue),
                  ),
                if (_locked)
                  Positioned(
                    left: 16,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: PlayerIconButton(
                        tooltip: '解锁',
                        onPressed: _unlock,
                        child: const AppIcon(
                          AppIconKind.unlock,
                          color: Colors.white70,
                        ),
                      ),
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

  Widget _buildOverlay(PreviewPlayerValue value) {
    return Column(
      children: [
        PlayerTopBar(
          title: widget.title,
          showActions: widget.onOpenExternal != null ||
              widget.onShareFile != null ||
              widget.downloadsController != null,
          onBack: () => Navigator.of(context).maybePop(),
          onOpenExternal: _openExternal,
          onShare: _share,
        ),
        const Spacer(),
        PlayerBottomBar(
          position: value.position,
          duration: value.duration,
          isPlaying: value.isPlaying,
          playbackSpeed: value.playbackSpeed,
          rotated: _rotated,
          previewPositionMs: _dragPositionMs,
          onPlayPause: () {
            if (value.isPlaying) {
              _player.pause();
            } else {
              _player.play();
            }
          },
          onSeek: (pos) {
            _player.seekTo(pos);
            setState(() => _dragPositionMs = null);
          },
          onSpeedSelected: _player.setPlaybackSpeed,
          onToggleOrientation: _toggleOrientation,
          onLock: _lock,
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}
