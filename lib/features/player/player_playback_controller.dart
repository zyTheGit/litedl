import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/player/playback_position_store.dart';
import 'package:litedl/features/player/player_device_controls.dart';
import 'package:litedl/features/player/player_quality_coordinator.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/features/player/quality_selector.dart';
import 'package:litedl/features/player/seek_loading_tracker.dart';
import 'package:litedl/shared/utils/formatters.dart';

/// 播放会话：持有 [PreviewPlayer] 生命周期，负责换源续播、屏幕常亮与画质自适应。
class PlayerPlaybackController extends ChangeNotifier {
  PlayerPlaybackController({
    required this._builder,
    required PlayerTarget target,
    required this.headers,
    required this._device,
    List<VideoVariant> variants = const [],
    Future<List<VideoVariant>> Function()? variantLoader,
    Duration stallWindow = const Duration(seconds: 30),
    int stallThreshold = 3,
    Duration minStallDuration = const Duration(milliseconds: 1500),
    Duration sustainedStallDuration = const Duration(seconds: 6),
    Duration downgradeCooldown = const Duration(seconds: 30),
    Duration seekGracePeriod = const Duration(seconds: 4),
    Duration Function()? now,
    PreviewPlayer? initialPlayer,
    this.onPlayerReleased,
  }) : _target = target {
    final sourceKey = switch (target) {
      NetworkTarget(:final url) => url,
      LocalTarget(:final path) => path,
    };
    _initialSourceKey = sourceKey;
    _quality = PlayerQualityCoordinator(
      variants: variants,
      variantLoader: variantLoader,
      sourceKey: sourceKey,
      stallWindow: stallWindow,
      stallThreshold: stallThreshold,
      minStallDuration: minStallDuration,
      sustainedStallDuration: sustainedStallDuration,
      downgradeCooldown: downgradeCooldown,
      seekGracePeriod: seekGracePeriod,
      now: now ?? _defaultNow,
      generation: () => _generation,
      isDisposed: () => _disposed,
      currentValue: () => _player.state.value,
      currentTarget: () => _target,
      swapTarget: (next, {restoreFromCurrent = false}) =>
          _swapTarget(next, restoreFromCurrent: restoreFromCurrent),
      showHint: _showHint,
      onChanged: () {
        if (!_disposed) notifyListeners();
      },
    );
    _player = initialPlayer ?? _create(target);
    _state.value = _player.state.value;
    _player.state.addListener(_handleState);
    _seekTracker = SeekLoadingTracker(
      isBuffering: () => _player.state.value.isBuffering,
      isActive: () => !_disposed,
      onChanged: () {
        if (!_disposed) notifyListeners();
      },
    );
  }

  final PreviewPlayerBuilder _builder;
  final Map<String, String> headers;
  final PlayerDeviceControls _device;
  final void Function(PreviewPlayer player)? onPlayerReleased;
  late final PlayerQualityCoordinator _quality;
  late final SeekLoadingTracker _seekTracker;
  late final String _initialSourceKey;

  late PreviewPlayer _player;
  PlayerTarget _target;
  final ValueNotifier<PreviewPlayerValue> _state =
      ValueNotifier(const PreviewPlayerValue());
  int _generation = 0;
  bool _disposed = false;
  bool _keepScreenOn = false;
  Duration? _startPosition;
  Timer? _hintTimer;
  String? _hint;
  double _normalSpeed = 1.0;
  bool _longPressBoosting = false;
  bool _speedChangedByUser = false;
  PlaybackPositionStore? _positionStore;

  static Duration _defaultNow() =>
      Duration(milliseconds: DateTime.now().millisecondsSinceEpoch);

  ValueListenable<PreviewPlayerValue> get state => _state;
  List<PlayerQuality> get qualityOptions => _quality.options;
  int get qualityIndex => _quality.index;
  PlayerQuality? get currentQuality => _quality.current;
  bool get hasQualityOptions => _quality.hasOptions;
  bool get qualityPinned => _quality.pinned;
  bool get qualityLoading => _quality.loading;
  bool get seekLoading => _seekTracker.isLoading(_state.value.isBuffering);
  String? get qualityHint => _hint;

  Widget buildView({
    BoxFit fit = BoxFit.contain,
    double? aspectRatioOverride,
  }) =>
      _player.buildView(fit: fit, aspectRatioOverride: aspectRatioOverride);

  Future<void> play() => _guarded(_player.play);

  Future<void> pause() async {
    _savePositionNow();
    _quality.onPaused();
    await _guarded(_player.pause);
  }

  Future<void> seekTo(Duration position) {
    _quality.armGracePeriod();
    _seekTracker.markSeek();
    return _guarded(() => _player.seekTo(position));
  }

  Future<void> setSpeed(double speed) async {
    _speedChangedByUser = true;
    _normalSpeed = speed;
    await _guarded(() => _player.setPlaybackSpeed(speed));
    unawaited(_saveSpeed(speed));
  }

  /// 双击控制：播放/暂停切换或相对快进/快退（默认 ±10s）。
  Future<void> handleDoubleTapZone(int zone) async {
    final val = _player.state.value;
    if (!val.initialized) return;
    if (zone == 0) {
      if (val.isPlaying) {
        await pause();
      } else {
        await play();
      }
      return;
    }
    final delta = Duration(seconds: zone < 0 ? -10 : 10);
    final nextMs = (val.position.inMilliseconds + delta.inMilliseconds)
        .clamp(0, val.duration.inMilliseconds);
    await seekTo(Duration(milliseconds: nextMs));
    _showHint(zone < 0 ? '快退 10 秒' : '快进 10 秒');
  }

  /// 长按屏幕临时 2.0x 倍速，松手恢复原倍速。
  Future<void> setLongPressBoost(bool active) async {
    if (active == _longPressBoosting) return;
    _longPressBoosting = active;
    if (active) {
      _normalSpeed = _player.state.value.playbackSpeed;
      await _guarded(() => _player.setPlaybackSpeed(2.0));
      _showHint('2.0x 倍速播放中');
    } else {
      await _guarded(() => _player.setPlaybackSpeed(_normalSpeed));
      if (!_disposed && _hint == '2.0x 倍速播放中') {
        _hint = null;
        notifyListeners();
      }
    }
  }

  Future<void> _guarded(Future<void> Function() action) async {
    try {
      await action();
    } on Object {
      // 播放器错误经 state 呈现
    }
  }

  Future<void> start({Duration? position}) async {
    _startPosition = position;
    _quality.armGracePeriod();
    if (_player.state.value.initialized) {
      if (position != null &&
          position > Duration.zero &&
          (_player.state.value.position - position).abs() >
              const Duration(milliseconds: 500)) {
        await _guarded(() => _player.seekTo(position));
      }
      if (!_disposed) {
        unawaited(_restoreSavedPosition(restorePosition: false));
      }
      unawaited(_quality.load());
      return;
    }
    await _initialize(position);
    if (!_disposed) {
      unawaited(_restoreSavedPosition(restorePosition: position == null));
    }
    unawaited(_quality.load());
  }

  Future<void> _restoreSavedPosition({required bool restorePosition}) async {
    try {
      _positionStore ??= await PlaybackPositionStore.create();
      final store = _positionStore!;
      final savedSpeed = store.loadSpeed(_initialSourceKey);
      if (savedSpeed != null && !_disposed && !_speedChangedByUser) {
        _normalSpeed = savedSpeed;
        await _guarded(() => _player.setPlaybackSpeed(savedSpeed));
      }
      if (!restorePosition) return;
      final saved = store.load(_initialSourceKey);
      if (saved == null || _disposed || !_player.state.value.initialized) return;
      final dur = _player.state.value.duration;
      if (dur > Duration.zero && saved < dur - const Duration(seconds: 5)) {
        await seekTo(saved);
        if (!_disposed) {
          _showHint('已恢复至 ${formatDuration(saved.inSeconds.toDouble())}');
        }
      }
    } on Object {
      // 测试宿主未初始化 SharedPreferences 时跳过记忆续播
    }
  }

  Future<void> _saveSpeed(double speed) async {
    try {
      _positionStore ??= await PlaybackPositionStore.create();
      await _positionStore!.saveSpeed(_initialSourceKey, speed);
    } on Object {
      // Playback remains usable when persistent settings are unavailable.
    }
  }

  void _savePositionNow() {
    final store = _positionStore;
    final val = _player.state.value;
    if (store == null || !val.initialized) return;
    unawaited(store.save(_initialSourceKey, val.position, val.duration));
  }

  Future<void> retry() async {
    final value = _player.state.value;
    final position = value.initialized ? value.position : _startPosition;
    await _swapTarget(_target, position: position, resumePlay: true);
  }

  Future<void> selectQuality(int index) => _quality.selectQuality(index);

  Future<void> resumeAuto() => _quality.resumeAuto();

  Future<void> _initialize(Duration? position) async {
    final player = _player;
    final token = _generation;
    try {
      await player.initialize();
      if (_disposed || token != _generation || !identical(player, _player)) return;
      _quality.armGracePeriod();
      if (position != null && position > Duration.zero) {
        await player.seekTo(position);
      }
    } on Object {
      // 错误经 state 呈现
    }
  }

  Future<void> _swapTarget(
    PlayerTarget target, {
    Duration? position,
    bool resumePlay = false,
    bool restoreFromCurrent = false,
  }) async {
    if (_disposed) return;
    final previous = _player.state.value;
    final resumePosition =
        position ?? (restoreFromCurrent ? previous.position : null);
    final playAfter = resumePlay || (restoreFromCurrent && previous.isPlaying);
    final token = ++_generation;
    _player.state.removeListener(_handleState);
    final old = _player;
    unawaited(_guarded(old.dispose));
    _target = target;
    _player = _create(target);
    _player.state.addListener(_handleState);
    _state.value = const PreviewPlayerValue();
    _keepScreenOn = false;
    _quality.onSwapTargetBegin();
    notifyListeners();

    await _initialize(resumePosition);
    if (_disposed || token != _generation) return;
    if (previous.playbackSpeed != 1.0) {
      await _guarded(() => _player.setPlaybackSpeed(previous.playbackSpeed));
    }
    if (previous.volume != 1.0) {
      await _guarded(() => _player.setVolume(previous.volume));
    }
    if (playAfter) await _guarded(_player.play);
  }

  void _handleState() {
    final value = _player.state.value;
    _state.value = value;
    final playing = value.isPlaying;
    if (playing != _keepScreenOn) {
      _keepScreenOn = playing;
      unawaited(_device.setKeepScreenOn(playing));
    }
    _quality.handlePlaybackState(value);
  }

  void _showHint(String text) {
    _hint = text;
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(milliseconds: 2600), () {
      if (_disposed) return;
      _hint = null;
      notifyListeners();
    });
    notifyListeners();
  }

  PreviewPlayer _create(PlayerTarget target) => _builder(target, headers: headers);

  @override
  void dispose() {
    _disposed = true;
    _savePositionNow();
    _hintTimer?.cancel();
    _seekTracker.dispose();
    _quality.dispose();
    _player.state.removeListener(_handleState);
    if (onPlayerReleased != null) {
      onPlayerReleased!(_player);
    } else {
      unawaited(_guarded(_player.dispose));
    }
    unawaited(_device.setKeepScreenOn(false));
    _state.dispose();
    super.dispose();
  }
}
