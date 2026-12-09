import 'dart:io' show File;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

/// 播放器状态快照（与 video_player 解耦，便于 Widget 测试注入假实现）。
@immutable
class PreviewPlayerValue {
  const PreviewPlayerValue({
    this.initialized = false,
    this.isPlaying = false,
    this.duration = Duration.zero,
    this.position = Duration.zero,
    this.volume = 1.0,
    this.playbackSpeed = 1.0,
    this.aspectRatio = 16 / 9,
    this.videoWidth = 0,
    this.videoHeight = 0,
    this.isBuffering = false,
    this.error,
  });

  final bool initialized;
  final bool isPlaying;
  final Duration duration;
  final Duration position;
  final double volume;
  final double playbackSpeed;
  final double aspectRatio;
  final double videoWidth;
  final double videoHeight;

  /// 网络流缓冲中（用于画质自适应降级判断）。
  final bool isBuffering;
  final String? error;

  bool get hasError => error != null;

  PreviewPlayerValue copyWith({
    bool? initialized,
    bool? isPlaying,
    Duration? duration,
    Duration? position,
    double? volume,
    double? playbackSpeed,
    double? aspectRatio,
    double? videoWidth,
    double? videoHeight,
    bool? isBuffering,
    String? error,
  }) {
    return PreviewPlayerValue(
      initialized: initialized ?? this.initialized,
      isPlaying: isPlaying ?? this.isPlaying,
      duration: duration ?? this.duration,
      position: position ?? this.position,
      volume: volume ?? this.volume,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      aspectRatio: aspectRatio ?? this.aspectRatio,
      videoWidth: videoWidth ?? this.videoWidth,
      videoHeight: videoHeight ?? this.videoHeight,
      isBuffering: isBuffering ?? this.isBuffering,
      error: error ?? this.error,
    );
  }
}

/// 播放数据源。
sealed class PlayerTarget {
  const PlayerTarget();
}

class NetworkTarget extends PlayerTarget {
  const NetworkTarget(this.url);
  final String url;
}

class LocalTarget extends PlayerTarget {
  const LocalTarget(this.path);
  final String path;
}

/// 播放器抽象：生产实现包装官方 [VideoPlayerController]，
/// Widget 测试可注入 [FakePreviewPlayer] 而无原生依赖。
abstract class PreviewPlayer {
  ValueListenable<PreviewPlayerValue> get state;

  Future<void> initialize();

  Future<void> play();

  Future<void> pause();

  Future<void> seekTo(Duration position);

  Future<void> setVolume(double volume);

  Future<void> setPlaybackSpeed(double speed);

  void addListener(VoidCallback listener);

  void removeListener(VoidCallback listener);

  Widget buildView({
    BoxFit fit = BoxFit.contain,
    double? aspectRatioOverride,
  });

  Future<void> dispose();
}

/// 播放器构建器：生产场景与 Widget 测试共用入口。
typedef PreviewPlayerBuilder = PreviewPlayer Function(
  PlayerTarget target, {
  Map<String, String> headers,
});

/// 默认生产构建器（video_player 官方实现）。
PreviewPlayer buildPreviewPlayer(
  PlayerTarget target, {
  Map<String, String> headers = const {},
}) {
  return switch (target) {
    NetworkTarget(url: final url) =>
      VpcPreviewPlayer.network(url, headers: headers),
    LocalTarget(path: final path) => VpcPreviewPlayer.local(path),
  };
}

/// 生产实现：基于官方 video_player（Media3/ExoPlayer）。
class VpcPreviewPlayer implements PreviewPlayer {
  VpcPreviewPlayer.network(
    String url, {
    Map<String, String> headers = const {},
  }) : this(NetworkTarget(url), headers: headers);

  VpcPreviewPlayer.local(String path)
    : this(LocalTarget(path));

  VpcPreviewPlayer(this._target, {this._headers = const {}});

  final PlayerTarget _target;
  final Map<String, String> _headers;

  VideoPlayerController? _controller;
  final ValueNotifier<PreviewPlayerValue> _state =
      ValueNotifier(const PreviewPlayerValue());
  bool _listening = false;

  @override
  ValueListenable<PreviewPlayerValue> get state => _state;

  /// 本地 content:// 或文件路径走本地源，否则按网络源（透传 Referer/Cookie/UA）。
  VideoPlayerController createController() {
    return switch (_target) {
      NetworkTarget(url: final url) => VideoPlayerController.networkUrl(
        Uri.parse(url),
        httpHeaders: _headers,
      ),
      LocalTarget(path: final path) => _localController(path),
    };
  }

  VideoPlayerController _localController(String path) {
    if (path.startsWith('content://') || path.startsWith('file://')) {
      return VideoPlayerController.contentUri(Uri.parse(path));
    }
    if (kIsWeb) {
      return VideoPlayerController.networkUrl(Uri.parse(path));
    }
    return VideoPlayerController.file(File(path));
  }

  void _sync() {
    final c = _controller;
    if (c == null || !_listening) return;
    final v = c.value;
    _state.value = _state.value.copyWith(
      isPlaying: v.isPlaying,
      duration: v.duration,
      position: v.position,
      volume: v.volume,
      playbackSpeed: v.playbackSpeed,
      aspectRatio: v.aspectRatio > 0 ? v.aspectRatio : 16 / 9,
      videoWidth: v.size.width,
      videoHeight: v.size.height,
      isBuffering: v.isBuffering,
    );
  }

  /// 幂等初始化：重复调用安全（重试场景）。
  @override
  Future<void> initialize() async {
    if (_controller != null) return;
    final VideoPlayerController c;
    try {
      c = createController();
    } on Object catch (e) {
      _state.value = _state.value.copyWith(error: '无法创建播放器：$e');
      rethrow;
    }
    _controller = c;
    try {
      await c.initialize();
      if (!_listening) {
        c.addListener(_sync);
        _listening = true;
      }
      _sync();
      _state.value = _state.value.copyWith(
        initialized: true,
        duration: c.value.duration,
        volume: c.value.volume,
        playbackSpeed: c.value.playbackSpeed,
        aspectRatio: c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9,
        videoWidth: c.value.size.width,
        videoHeight: c.value.size.height,
        isBuffering: c.value.isBuffering,
      );
    } catch (e) {
      _state.value = _state.value.copyWith(error: '加载失败：$e');
      rethrow;
    }
  }

  @override
  Future<void> play() => _controller?.play() ?? Future.value();

  @override
  Future<void> pause() => _controller?.pause() ?? Future.value();

  @override
  Future<void> seekTo(Duration position) =>
      _controller?.seekTo(position) ?? Future.value();

  @override
  Future<void> setVolume(double volume) =>
      _controller?.setVolume(volume) ?? Future.value();

  @override
  Future<void> setPlaybackSpeed(double speed) =>
      _controller?.setPlaybackSpeed(speed) ?? Future.value();

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _state.removeListener(listener);

  @override
  Widget buildView({
    BoxFit fit = BoxFit.contain,
    double? aspectRatioOverride,
  }) {
    final controller = _controller;
    if (controller == null) {
      return const ColoredBox(color: Color(0xFF000000));
    }
    final rawRatio =
        controller.value.aspectRatio > 0 ? controller.value.aspectRatio : 16 / 9;
    final ar = aspectRatioOverride ?? rawRatio;
    final size = controller.value.size;
    final videoW = (aspectRatioOverride == null && size.width > 0)
        ? size.width
        : ar * 1000;
    final videoH = (aspectRatioOverride == null && size.height > 0)
        ? size.height
        : 1000.0;
    return ColoredBox(
      color: const Color(0xFF000000),
      child: SizedBox.expand(
        child: ClipRect(
          child: FittedBox(
            fit: fit,
            child: SizedBox(
              width: videoW,
              height: videoH,
              child: VideoPlayer(controller),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    final c = _controller;
    _controller = null;
    if (c != null) {
      if (_listening) {
        c.removeListener(_sync);
        _listening = false;
      }
      await c.dispose();
    }
    _state.dispose();
  }
}
