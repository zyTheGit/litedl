import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/features/player/quality_selector.dart';

/// 播放器的画质自适应与手动锁定协调器。
///
/// 收口变体加载、宽限期防抖、持续缓冲降级计时与 `PlayerQualityPinStore` 记忆，
/// 避免 `PlayerPlaybackController` 单文件超出规模上限。
class PlayerQualityCoordinator {
  PlayerQualityCoordinator({
    required this.variants,
    required this.variantLoader,
    required this.sourceKey,
    required this.stallWindow,
    required this.stallThreshold,
    required this.minStallDuration,
    required this.sustainedStallDuration,
    required this.downgradeCooldown,
    required this.seekGracePeriod,
    required this.now,
    required this.generation,
    required this.isDisposed,
    required this.currentValue,
    required this.currentTarget,
    required this.swapTarget,
    required this.showHint,
    required this.onChanged,
  });

  final List<VideoVariant> variants;
  final Future<List<VideoVariant>> Function()? variantLoader;
  final String sourceKey;
  final Duration stallWindow;
  final int stallThreshold;
  final Duration minStallDuration;
  final Duration sustainedStallDuration;
  final Duration downgradeCooldown;
  final Duration seekGracePeriod;
  final Duration Function() now;
  final int Function() generation;
  final bool Function() isDisposed;
  final PreviewPlayerValue Function() currentValue;
  final PlayerTarget Function() currentTarget;
  final Future<void> Function(PlayerTarget target, {bool restoreFromCurrent})
      swapTarget;
  final void Function(String text) showHint;
  final VoidCallback onChanged;

  QualitySelector? _quality;
  bool _loading = false;
  bool _buffering = false;
  Timer? _sustainedTimer;
  Duration _ignoreBufferingUntil = Duration.zero;

  List<PlayerQuality> get options => _quality?.options ?? const [];
  int get index => _quality?.index ?? 0;
  PlayerQuality? get current => _quality?.current;
  bool get hasOptions => (_quality?.options.length ?? 0) > 1;
  bool get pinned => _quality?.pinned ?? false;
  bool get loading => _loading;

  void armGracePeriod() {
    _ignoreBufferingUntil = now() + seekGracePeriod;
    _sustainedTimer?.cancel();
    _quality?.resetBuffering();
  }

  void onPaused() {
    _sustainedTimer?.cancel();
    _quality?.resetBuffering();
  }

  void onSwapTargetBegin() {
    _sustainedTimer?.cancel();
    _buffering = false;
    armGracePeriod();
  }

  Future<void> load() async {
    if (isDisposed() || _quality != null || _loading) return;
    if (variants.isNotEmpty) {
      await _install(variants);
      return;
    }
    final loader = variantLoader;
    if (loader == null) return;
    _loading = true;
    onChanged();
    try {
      final loaded = await loader();
      if (!isDisposed()) await _install(loaded);
    } on Object {
      // 探测失败时不展示画质入口
    } finally {
      _loading = false;
      if (!isDisposed()) onChanged();
    }
  }

  Future<void> _install(List<VideoVariant> list) async {
    final opts = PlayerQuality.fromVariants(list);
    if (opts.length < 2) {
      onChanged();
      return;
    }
    final selector = QualitySelector(
      options: opts,
      stallWindow: stallWindow,
      stallThreshold: stallThreshold,
      minStallDuration: minStallDuration,
      sustainedStallDuration: sustainedStallDuration,
      downgradeCooldown: downgradeCooldown,
    );
    _quality = selector;
    final currentUrl = switch (currentTarget()) {
      NetworkTarget(:final url) => url,
      LocalTarget(:final path) => path,
    };
    final pinnedUrl = PlayerQualityPinStore.get(sourceKey);
    if (pinnedUrl != null) {
      final pinnedIdx = opts.indexWhere((o) => o.url == pinnedUrl);
      if (pinnedIdx >= 0) {
        selector.pin(pinnedIdx);
        if (currentUrl != opts[pinnedIdx].url) {
          await swapTarget(
            NetworkTarget(opts[pinnedIdx].url),
            restoreFromCurrent: true,
          );
        }
        onChanged();
        return;
      }
    }
    // 自动档也要让实际码流与界面标签一致：底栏展示的是最高档 currentQuality，
    // 若仍停留在原始 source（可能是低码率直链），就会出现"显示 1080P 却不是 1080P"。
    if (currentTarget() is NetworkTarget && currentUrl != opts.first.url) {
      await swapTarget(
        NetworkTarget(opts.first.url),
        restoreFromCurrent: true,
      );
    }
    final val = currentValue();
    if (_buffering && val.initialized && val.isPlaying && now() >= _ignoreBufferingUntil) {
      selector.onBufferingChanged(true, now());
      _scheduleSustained(selector);
    }
    onChanged();
  }

  Future<void> selectQuality(int idx) async {
    final selector = _quality;
    if (selector == null || idx < 0 || idx >= selector.options.length) return;
    _sustainedTimer?.cancel();
    final option = selector.options[idx];
    final target = currentTarget();
    final sameTarget = target is NetworkTarget && target.url == option.url;
    if (selector.pinned && selector.index == idx && sameTarget) return;
    selector.pin(idx);
    await PlayerQualityPinStore.set(sourceKey, option.url);
    onChanged();
    if (sameTarget) {
      showHint('已固定画质 ${option.label}');
      return;
    }
    await swapTarget(NetworkTarget(option.url), restoreFromCurrent: true);
    if (!isDisposed() && !currentValue().hasError) {
      showHint('已切换并固定至 ${option.label}');
    }
  }

  Future<void> resumeAuto() async {
    final selector = _quality;
    if (selector == null) return;
    selector.resumeAuto();
    await PlayerQualityPinStore.remove(sourceKey);
    onChanged();
    showHint('已开启画质自动适应');
  }

  void handlePlaybackState(PreviewPlayerValue value) {
    final selector = _quality;
    final currentNow = now();
    if (!value.initialized || !value.isPlaying || currentNow < _ignoreBufferingUntil) {
      _buffering = value.isBuffering;
      _sustainedTimer?.cancel();
      selector?.resetBuffering();
      return;
    }
    if (selector == null || selector.pinned) {
      _buffering = value.isBuffering;
      _sustainedTimer?.cancel();
      return;
    }
    if (value.isBuffering == _buffering) return;
    _buffering = value.isBuffering;
    if (_buffering) {
      selector.onBufferingChanged(true, currentNow);
      _scheduleSustained(selector);
    } else {
      _sustainedTimer?.cancel();
      if (selector.onBufferingChanged(false, currentNow)) {
        unawaited(_autoDowngrade(selector.current));
      }
    }
  }

  void _scheduleSustained(QualitySelector selector) {
    _sustainedTimer?.cancel();
    if (selector.pinned || !selector.canDowngrade) return;
    _sustainedTimer = Timer(selector.sustainedStallDuration, () {
      if (isDisposed() || !identical(_quality, selector) || selector.pinned) return;
      if (selector.checkSustainedBuffering(now())) {
        unawaited(_autoDowngrade(selector.current));
      }
    });
  }

  Future<void> _autoDowngrade(PlayerQuality option) async {
    final selector = _quality;
    if (isDisposed() || selector == null || selector.pinned) return;
    final expectedGen = generation() + 1;
    await swapTarget(NetworkTarget(option.url), restoreFromCurrent: true);
    if (isDisposed() || generation() != expectedGen || selector.pinned) return;
    showHint(
      currentValue().hasError ? '画质切换失败' : '网络较慢，已自动切换至 ${option.label}',
    );
  }

  void dispose() {
    _sustainedTimer?.cancel();
  }
}
