import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// 手动锁定画质记忆：内存热缓存 + SharedPreferences 落盘。
///
/// 进程级 [get] 保持同步，供播放器初始化时读取；[set]/[remove] 在更新内存后
/// 异步落盘，冷启动由 [attach] 一次性回填。未 attach 时退化为纯内存实现
/// （Widget 测试无需 SharedPreferences）。
class PlayerQualityPinStore {
  PlayerQualityPinStore._();

  static const int _maxEntries = 32;
  static const String _kPins = 'cfg_player_quality_pins';
  static final LinkedHashMap<String, String> _pins =
      LinkedHashMap<String, String>();
  static SharedPreferences? _prefs;

  /// 冷启动回填持久化锁档；坏数据降级为空，不阻断播放。
  static Future<void> attach(SharedPreferences prefs) async {
    _prefs = prefs;
    final raw = prefs.getString(_kPins);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _pins.clear();
      for (final entry in decoded.entries) {
        if (entry.value is String && entry.value.isNotEmpty) {
          _pins[entry.key] = entry.value as String;
        }
      }
      _trim();
    } catch (_) {
      _pins.clear();
    }
  }

  static String? get(String sourceKey) => _pins[sourceKey];

  static Future<void> set(String sourceKey, String variantUrl) async {
    if (sourceKey.isEmpty || variantUrl.isEmpty) return;
    _pins.remove(sourceKey);
    _pins[sourceKey] = variantUrl;
    _trim();
    await _persist();
  }

  static Future<void> remove(String sourceKey) async {
    if (_pins.remove(sourceKey) == null) return;
    await _persist();
  }

  /// 仅清内存热缓存（测试隔离用）；落盘数据由 [attach] 时整体覆盖。
  static void clear() => _pins.clear();

  static void _trim() {
    while (_pins.length > _maxEntries) {
      _pins.remove(_pins.keys.first);
    }
  }

  static Future<void> _persist() async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setString(_kPins, jsonEncode(_pins));
  }
}

/// 画质选择与自适应降级策略（纯逻辑，无 Flutter 依赖）。
///
/// 默认开启自动适应；仅统计真实长缓冲（>= [minStallDuration]）或在连续卡死
/// [sustainedStallDuration] 时降级，两次降级之间有 [downgradeCooldown] 冷却期；
/// 手动选档即“钉住”，绝对不再自动切换，除非显式调用 [resumeAuto]。
class QualitySelector {
  QualitySelector({
    required this.options,
    this.stallWindow = const Duration(seconds: 30),
    this.stallThreshold = 3,
    this.minStallDuration = const Duration(milliseconds: 1500),
    this.sustainedStallDuration = const Duration(seconds: 6),
    this.downgradeCooldown = const Duration(seconds: 30),
  })  : assert(options.isNotEmpty),
        assert(stallThreshold > 0),
        _index = 0;

  final List<PlayerQuality> options;
  final Duration stallWindow;
  final int stallThreshold;
  final Duration minStallDuration;
  final Duration sustainedStallDuration;
  final Duration downgradeCooldown;

  int _index;
  bool _pinned = false;
  bool _buffering = false;
  Duration? _bufferingStartedAt;
  Duration? _lastDowngradeAt;
  final List<Duration> _stallStarts = [];

  int get index => _index;
  PlayerQuality get current => options[_index];
  bool get pinned => _pinned;
  bool get canDowngrade => _index < options.length - 1;

  bool _inCooldown(Duration now) {
    final last = _lastDowngradeAt;
    return last != null && now - last < downgradeCooldown;
  }

  /// 清空当前正在进行中的缓冲状态（用于 seek / 切后台 / 换档后重计）。
  void resetBuffering() {
    _buffering = false;
    _bufferingStartedAt = null;
  }

  /// 手动选档：钉住该档位并清空停滞计数。
  void pin(int index) {
    _index = index.clamp(0, options.length - 1);
    _pinned = true;
    _stallStarts.clear();
    resetBuffering();
  }

  /// 恢复自动适应（保持当前档位，重新开始统计）。
  void resumeAuto() {
    _pinned = false;
    _stallStarts.clear();
    _lastDowngradeAt = null;
    resetBuffering();
  }

  /// 采样缓冲状态变化：短于 [minStallDuration] 的瞬时抖动忽略，
  /// 真实缓冲在窗口内达到 [stallThreshold] 次且不在冷却期时降一档。
  bool onBufferingChanged(bool buffering, Duration now) {
    if (buffering == _buffering) return false;
    _buffering = buffering;
    if (buffering) {
      _bufferingStartedAt = now;
      return false;
    }
    final startedAt = _bufferingStartedAt;
    _bufferingStartedAt = null;
    if (startedAt == null) return false;
    final elapsed = now - startedAt;
    if (elapsed < minStallDuration) return false;
    if (_pinned || !canDowngrade || _inCooldown(now)) return false;

    _stallStarts.removeWhere((start) => now - start > stallWindow);
    _stallStarts.add(now);
    if (_stallStarts.length < stallThreshold) return false;
    _index++;
    _stallStarts.clear();
    _lastDowngradeAt = now;
    return true;
  }

  /// 若当前仍在持续缓冲且已超过 [sustainedStallDuration]，触发一次降级。
  bool checkSustainedBuffering(Duration now) {
    final startedAt = _bufferingStartedAt;
    if (!_buffering || startedAt == null) return false;
    if (_pinned || !canDowngrade || _inCooldown(now)) return false;
    if (now - startedAt < sustainedStallDuration) return false;
    _index++;
    _bufferingStartedAt = now;
    _stallStarts.clear();
    _lastDowngradeAt = now;
    return true;
  }
}
