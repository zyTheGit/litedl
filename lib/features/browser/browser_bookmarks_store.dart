import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 单条浏览器书签（纯数据，可 JSON 编解码）。
@immutable
class BrowserBookmark {
  const BrowserBookmark({
    required this.url,
    required this.title,
    required this.createdAtMs,
  });

  final String url;
  final String title;
  final int createdAtMs;

  String get hostLabel => Uri.tryParse(url)?.host ?? '';

  /// 标题为空时退回域名或原始 URL，避免列表留白。
  String get displayTitle {
    final trimmed = title.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final host = hostLabel;
    return host.isEmpty ? url : host;
  }

  BrowserBookmark copyWith({String? title, int? createdAtMs}) {
    return BrowserBookmark(
      url: url,
      title: title ?? this.title,
      createdAtMs: createdAtMs ?? this.createdAtMs,
    );
  }

  Map<String, dynamic> toMap() => {
        'url': url,
        'title': title,
        'createdAtMs': createdAtMs,
      };

  static BrowserBookmark? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final url = raw['url']?.toString().trim() ?? '';
    if (url.isEmpty) return null;
    final created = raw['createdAtMs'];
    return BrowserBookmark(
      url: url,
      title: raw['title']?.toString() ?? '',
      createdAtMs: created is int ? created : int.tryParse('$created') ?? 0,
    );
  }

  static List<BrowserBookmark> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .map(BrowserBookmark.fromMap)
          .whereType<BrowserBookmark>()
          .toList();
    } on FormatException {
      return const [];
    }
  }

  static String encodeList(List<BrowserBookmark> items) =>
      jsonEncode(items.map((e) => e.toMap()).toList());
}

/// 浏览器书签存储（ChangeNotifier + SharedPreferences，最新收藏在前）。
class BrowserBookmarksStore extends ChangeNotifier {
  BrowserBookmarksStore(
    this._prefs, {
    this.maxEntries = defaultMaxEntries,
  }) : _items = _loadInitial(_prefs, maxEntries);

  static const String storageKey = 'cfg_browser_bookmarks';
  static const int defaultMaxEntries = 100;

  final SharedPreferences _prefs;
  final int maxEntries;
  final List<BrowserBookmark> _items;

  List<BrowserBookmark> get items => List.unmodifiable(_items);
  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;

  static Future<BrowserBookmarksStore> create({
    int maxEntries = defaultMaxEntries,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    return BrowserBookmarksStore(prefs, maxEntries: maxEntries);
  }

  static List<BrowserBookmark> _loadInitial(
    SharedPreferences prefs,
    int maxEntries,
  ) {
    final decoded = BrowserBookmark.decodeList(prefs.getString(storageKey));
    final seen = <String>{};
    final result = <BrowserBookmark>[];
    for (final item in decoded) {
      final normalized = normalizeUrl(item.url);
      if (normalized == null || !seen.add(normalized)) continue;
      result.add(
        BrowserBookmark(
          url: normalized,
          title: item.title.trim(),
          createdAtMs: item.createdAtMs,
        ),
      );
      if (result.length >= maxEntries) break;
    }
    return result;
  }

  /// 仅放行 http/https 网页地址，过滤 about:blank、data:、file: 等非网页地址。
  static String? normalizeUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    return uri.toString();
  }

  bool contains(String url) {
    final normalized = normalizeUrl(url);
    if (normalized == null) return false;
    return _items.any((e) => e.url == normalized);
  }

  /// 添加或更新书签（同 URL 去重并更新标题），返回是否发生有效写入。
  Future<bool> add(
    String url,
    String title, {
    int? createdAtMs,
  }) async {
    final normalized = normalizeUrl(url);
    if (normalized == null) return false;
    final trimmedTitle = title.trim();
    final timestamp = createdAtMs ?? DateTime.now().millisecondsSinceEpoch;
    final existingIdx = _items.indexWhere((e) => e.url == normalized);

    if (existingIdx >= 0) {
      final old = _items[existingIdx];
      final nextTitle = trimmedTitle.isNotEmpty ? trimmedTitle : old.title;
      if (existingIdx == 0 && nextTitle == old.title) {
        return false;
      }
      _items.removeAt(existingIdx);
      _items.insert(
        0,
        old.copyWith(title: nextTitle, createdAtMs: timestamp),
      );
    } else {
      _items.insert(
        0,
        BrowserBookmark(
          url: normalized,
          title: trimmedTitle,
          createdAtMs: timestamp,
        ),
      );
      if (_items.length > maxEntries) {
        _items.removeRange(maxEntries, _items.length);
      }
    }

    notifyListeners();
    await _persist();
    return true;
  }

  /// 移除指定 URL 的书签。
  Future<bool> remove(String url) async {
    final normalized = normalizeUrl(url);
    if (normalized == null) return false;
    final before = _items.length;
    _items.removeWhere((e) => e.url == normalized);
    if (_items.length == before) return false;
    notifyListeners();
    await _persist();
    return true;
  }

  /// 清空全部书签。
  Future<bool> clear() async {
    if (_items.isEmpty) return false;
    _items.clear();
    notifyListeners();
    await _prefs.remove(storageKey);
    return true;
  }

  Future<void> _persist() =>
      _prefs.setString(storageKey, BrowserBookmark.encodeList(_items));
}
