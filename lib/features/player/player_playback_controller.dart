import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/player/player_device_controls.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/features/player/quality_selector.dart';

/// 播放会话：持有 [PreviewPlayer] 生命周期，负责换源续播、屏幕常亮与画质自适应。
///
/// 换画质时销毁旧播放器并按新模式重建，随后恢复进度、倍速、音量与播放状态；
/// 连续缓冲达到阈值且未手动钉档时自动降一档，并通过 [qualityHint] 提示。
class PlayerPlaybackController extends ChangeNotifier {
  PlayerPlaybackController({
    required this._builder,
    required PlayerTarget target,
    required this.headers,
    required this._device,
    this._variants = const [],
    this._variantLoader,
    this.stallWindow = const Duration(seconds: 10),
    this.stallThreshold = 3,
  }) : _target = target {
    _player = _create(target);
    _player.state.addListener(_handleState);
  }  final PreviewPlayerBuilder _builder;
  final Map<String, String> headers;
  final PlayerDeviceControls _device;
  final List<VideoVariant> _variants;
  final Future<List<VideoVariant>> Function()? _variantLoader;
  final Duration stallWindow;
  final int stallThreshold;

  late PreviewPlayer _player;
  PlayerTarget _target;
  final ValueNotifier<PreviewPlayerValue> _state =
      ValueNotifier(const PreviewPlayerValue());
  int _generation = 0;
  bool _disposed = false;
  bool _keepScreenOn = false;
  bool _buffering = false;
  Duration? _startPosition;
  Timer? _hintTimer;
  QualitySelector? _quality;
  bool _qualityLoading = false;
  String? _hint;

  /// 可跨换源稳定订阅的状态镜像。
  ValueListenable<PreviewPlayerValue> get state => _state;

  List<PlayerQuality> get qualityOptions => _quality?.options ?? const [];
  int get qualityIndex => _quality?.index ?? 0;
  PlayerQuality? get currentQuality => _quality?.current;
  bool get hasQualityOptions => (_quality?.options.length ?? 0) > 1;
  bool get qualityPinned => _quality?.pinned ?? false;
  bool get qualityLoading => _qualityLoading;
  String? get qualityHint => _hint;

  Widget buildView() => _player.buildView();

  Future<void> play() => _guarded(_player.play);

  Future<void> pause() => _guarded(_player.pause);

  Future<void> seekTo(Duration position) => _guarded(() => _player.seekTo(position));

  Future<void> setSpeed(double speed) =>
      _guarded(() => _player.setPlaybackSpeed(speed));

  Future<void> _guarded(Future<void> Function() action) async {
    try {
      await action();
    } on Object {
      // 播放器错误经 state 呈现
    }
  }

  Future<void> start({Duration? position}) async {
    _startPosition = position;
    await _initialize(position);
    unawaited(_loadQuality());
  }

  Future<void> retry() async {
    final value = _player.state.value;
    final position = value.initialized ? value.position : _startPosition;
    await _swapTarget(_target, position: position, resumePlay: true);
  }

  Future<void> selectQuality(int index) async {
    final selector = _quality;
    if (selector == null || index < 0 || index >= selector.options.length) {
      return;
    }
    if (selector.pinned && selector.index == index) return;
    final option = selector.options[index];
    selector.pin(index);
    notifyListeners();
    await _swapTarget(NetworkTarget(option.url), restoreFromCurrent: true);
  }

  void resumeAuto() {
    _quality?.resumeAuto();
    notifyListeners();
  }

  Future<void> _initialize(Duration? position) async {
    final player = _player;
    final token = _generation;
    try {
      await player.initialize();
      if (_disposed || token != _generation || !identical(player, _player)) {
        return;
      }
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
    _buffering = false;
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

  Future<void> _loadQuality() async {
    if (_disposed || _quality != null || _qualityLoading) return;
    if (_variants.isNotEmpty) {
      _installQuality(_variants);
      return;
    }
    final loader = _variantLoader;
    if (loader == null) return;
    _qualityLoading = true;
    notifyListeners();
    try {
      final variants = await loader();
      if (!_disposed) _installQuality(variants);
    } on Object {
      // 探测失败时不展示画质入口
    } finally {
      _qualityLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _installQuality(List<VideoVariant> variants) {
    final options = PlayerQuality.fromVariants(variants);
    if (options.length < 2) {
      notifyListeners();
      return;
    }
    _quality = QualitySelector(
      options: options,
      stallWindow: stallWindow,
      stallThreshold: stallThreshold,
    );
    if (_buffering) {
      _quality!.onBufferingChanged(true, _now());
    }
    notifyListeners();
  }

  void _handleState() {
    final value = _player.state.value;
    _state.value = value;
    final playing = value.isPlaying;
    if (playing != _keepScreenOn) {
      _keepScreenOn = playing;
      unawaited(_device.setKeepScreenOn(playing));
    }
    if (value.isBuffering == _buffering) return;
    _buffering = value.isBuffering;
    final selector = _quality;
    if (selector == null) return;
    if (selector.onBufferingChanged(_buffering, _now())) {
      unawaited(_autoDowngrade(selector.current));
    }
  }

  Future<void> _autoDowngrade(PlayerQuality option) async {
    await _swapTarget(NetworkTarget(option.url), restoreFromCurrent: true);
    if (_disposed) return;
    if (_player.state.value.hasError) {
      _showHint('画质切换失败');
    } else {
      _showHint('网络较慢，已自动切换至 ${option.label}');
    }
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

  Duration _now() =>
      Duration(milliseconds: DateTime.now().millisecondsSinceEpoch);

  PreviewPlayer _create(PlayerTarget target) => _builder(target, headers: headers);

  @override
  void dispose() {
    _disposed = true;
    _hintTimer?.cancel();
    _player.state.removeListener(_handleState);
    unawaited(_guarded(_player.dispose));
    unawaited(_device.setKeepScreenOn(false));
    _state.dispose();
    super.dispose();
  }
}
