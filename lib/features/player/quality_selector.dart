import 'package:flutter/foundation.dart';
import 'package:litedl/core/models/download_models.dart';

/// 播放器可选画质（单一视频流直链）。
@immutable
class PlayerQuality {
  const PlayerQuality({
    required this.url,
    required this.label,
    required this.codecLabel,
    this.height = 0,
    this.bandwidth = 0,
  });

  final String url;
  final String label;
  final String codecLabel;
  final int height;
  final int bandwidth;

  String get detail {
    final h265 = _isH265(codecLabel);
    final codec = h265 ? 'H.265' : (codecLabel.isEmpty ? '' : codecLabel);
    if (height <= 0) return codec;
    return codec.isEmpty ? '${height}P' : '${height}P · $codec';
  }

  static bool _isH265(String raw) {
    final upper = raw.toUpperCase();
    return upper.contains('265') || upper.contains('HEVC');
  }

  /// 由探测变体生成画质列表（高清在前，同分辨率 H.265 优先）。
  ///
  /// 含独立音轨组的变体需要双流混播，当前播放器无法承载，直接剔除。
  static List<PlayerQuality> fromVariants(List<VideoVariant> variants) {
    final seen = <String>{};
    final list = <PlayerQuality>[];
    for (final variant in variants) {
      if (variant.url.isEmpty ||
          variant.effectiveHasSeparateAudio ||
          !seen.add(variant.url)) {
        continue;
      }
      final rawLabel = variant.qualityLabel.trim();
      list.add(PlayerQuality(
        url: variant.url,
        label: rawLabel.isEmpty || rawLabel == '默认画质'
            ? (variant.height > 0 ? '${variant.height}P' : '原画')
            : rawLabel,
        codecLabel: variant.codecLabel,
        height: variant.height,
        bandwidth: variant.bandwidth,
      ));
    }
    list.sort((a, b) {
      if (a.height != b.height) return b.height - a.height;
      final ah265 = _isH265(a.codecLabel);
      final bh265 = _isH265(b.codecLabel);
      if (ah265 != bh265) return ah265 ? -1 : 1;
      return b.bandwidth - a.bandwidth;
    });
    return list;
  }
}

/// 画质选择与自适应降级策略（纯逻辑，无 Flutter 依赖）。
///
/// 默认锁定最高档；连续发生缓冲（停滞）达到 [stallThreshold] 次且间隔在
/// [stallWindow] 内时自动降一档；手动选档即“钉住”，不再自动降级。
class QualitySelector {
  QualitySelector({
    required this.options,
    this.stallWindow = const Duration(seconds: 10),
    this.stallThreshold = 3,
  })  : assert(options.isNotEmpty),
        assert(stallThreshold > 0),
        _index = 0;

  final List<PlayerQuality> options;
  final Duration stallWindow;
  final int stallThreshold;

  int _index;
  bool _pinned = false;
  bool _buffering = false;
  final List<Duration> _stallStarts = [];

  int get index => _index;
  PlayerQuality get current => options[_index];
  bool get pinned => _pinned;
  bool get canDowngrade => _index < options.length - 1;

  /// 手动选档：钉住该档位并清空停滞计数。
  void pin(int index) {
    _index = index.clamp(0, options.length - 1);
    _pinned = true;
    _stallStarts.clear();
  }

  /// 恢复自动适应（保持当前档位，重新开始统计）。
  void resumeAuto() {
    _pinned = false;
    _stallStarts.clear();
  }

  /// 采样缓冲状态：窗口内缓冲次数达阈值时自动降一档。
  ///
  /// 返回 true 表示本次触发了自动降级（[index] 已下调）。
  bool onBufferingChanged(bool buffering, Duration now) {
    if (buffering == _buffering) return false;
    _buffering = buffering;
    if (!buffering) return false;
    _stallStarts.removeWhere((start) => now - start > stallWindow);
    _stallStarts.add(now);
    if (_pinned ||
        _stallStarts.length < stallThreshold ||
        !canDowngrade) {
      return false;
    }
    _index++;
    _stallStarts.clear();
    return true;
  }
}
