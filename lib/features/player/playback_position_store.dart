import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 本地视频播放进度记忆（最多保留 50 条，低于 5 秒或临近结尾不保存）。
class PlaybackPositionStore {
  PlaybackPositionStore._(this._prefs);

  static const _kPositions = 'cfg_playback_positions';
  static const _kSpeeds = 'cfg_playback_speeds';
  static const int maxEntries = 50;

  final SharedPreferences _prefs;

  static Future<PlaybackPositionStore> create() async {
    final prefs = await SharedPreferences.getInstance();
    return PlaybackPositionStore._(prefs);
  }

  static PlaybackPositionStore fromPrefs(SharedPreferences prefs) =>
      PlaybackPositionStore._(prefs);

  Map<String, int> _readAll() {
    final raw = _prefs.getString(_kPositions);
    if (raw == null || raw.isEmpty) return <String, int>{};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, (v as num).toInt()));
    } catch (_) {
      return <String, int>{};
    }
  }

  Duration? load(String sourceKey) {
    if (sourceKey.isEmpty) return null;
    final ms = _readAll()[sourceKey];
    if (ms == null || ms < 5000) return null;
    return Duration(milliseconds: ms);
  }

  double? loadSpeed(String sourceKey) {
    if (sourceKey.isEmpty) return null;
    final raw = _prefs.getString(_kSpeeds);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final speed = (decoded[sourceKey] as num?)?.toDouble();
      if (speed == null || ![0.5, 1.0, 1.25, 1.5, 2.0].contains(speed)) {
        return null;
      }
      return speed;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSpeed(String sourceKey, double speed) async {
    if (sourceKey.isEmpty || ![0.5, 1.0, 1.25, 1.5, 2.0].contains(speed)) return;
    final map = <String, double>{};
    final raw = _prefs.getString(_kSpeeds);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is num) map[entry.key] = (entry.value as num).toDouble();
        }
      } catch (_) {
        map.clear();
      }
    }
    map.remove(sourceKey);
    map[sourceKey] = speed;
    while (map.length > maxEntries) {
      map.remove(map.keys.first);
    }
    await _prefs.setString(_kSpeeds, jsonEncode(map));
  }

  Future<void> save(
    String sourceKey,
    Duration position,
    Duration duration,
  ) async {
    if (sourceKey.isEmpty || duration <= Duration.zero) return;
    final map = _readAll();
    final remaining = duration - position;
    if (position.inMilliseconds < 5000 || remaining.inMilliseconds < 5000) {
      if (map.remove(sourceKey) != null) {
        await _prefs.setString(_kPositions, jsonEncode(map));
      }
      return;
    }
    map.remove(sourceKey);
    map[sourceKey] = position.inMilliseconds;
    while (map.length > maxEntries) {
      map.remove(map.keys.first);
    }
    await _prefs.setString(_kPositions, jsonEncode(map));
  }
}
