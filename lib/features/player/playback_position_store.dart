import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 本地视频播放进度记忆（最多保留 50 条，低于 5 秒或临近结尾不保存）。
class PlaybackPositionStore {
  PlaybackPositionStore._(this._prefs);

  static const _kPositions = 'cfg_playback_positions';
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
