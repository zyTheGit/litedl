import 'package:flutter/foundation.dart';
import 'package:litedl/core/models/browser_history_entry.dart';

/// 浏览记录的内存模型：去重、置顶、限长，便于单测。
///
/// 规则：
/// - 只收 `http/https`（`about:blank`、`data:`、`file:` 不入库）；
/// - 同一 URL 再次访问只保留一条，并提到最前、刷新访问时间；
/// - 超过 [maxEntries] 从尾部丢弃最旧记录。
///
/// 本身是 [ChangeNotifier]：内容变化既落盘也通知界面，避免清空后计数滞后。
class BrowserHistoryLog extends ChangeNotifier {
  BrowserHistoryLog({
    this.maxEntries = defaultMaxEntries,
    Iterable<BrowserHistoryEntry> initial = const [],
    this.onChanged,
  }) : _entries = initial.take(maxEntries).toList();

  static const int defaultMaxEntries = 200;

  /// SharedPreferences 键名（由 `AppSettingsStore` 使用）。
  static const String storageKey = 'cfg_browser_history';

  final int maxEntries;

  /// 内容发生变化时回调（调用方接存储写盘），避免每个入口都手动落盘。
  final void Function(List<BrowserHistoryEntry> entries)? onChanged;

  final List<BrowserHistoryEntry> _entries;

  /// 最新访问在前。
  List<BrowserHistoryEntry> get entries => List.unmodifiable(_entries);
  int get length => _entries.length;
  bool get isEmpty => _entries.isEmpty;
  bool get isNotEmpty => _entries.isNotEmpty;

  /// 记录一次访问。返回 `true` 表示需要落盘（顺序或内容有变）。
  bool record(String url, {String title = '', int? visitedAt}) {
    final normalized = normalizeUrl(url);
    if (normalized == null) return false;
    final timestamp = visitedAt ?? DateTime.now().millisecondsSinceEpoch;
    final trimmedTitle = title.trim();
    final existing = _entries.indexWhere((e) => e.url == normalized);
    final currentTitle = existing >= 0 ? _entries[existing].title : '';
    final nextTitle = trimmedTitle.isNotEmpty ? trimmedTitle : currentTitle;

    if (existing == 0) {
      // 同页刷新 / SPA 重入：只更新时间，不重排，也省一次写盘。
      _entries[0] = _entries[0].copyWith(title: nextTitle, visitedAt: timestamp);
      final titleChanged = trimmedTitle.isNotEmpty && trimmedTitle != currentTitle;
      if (titleChanged) _notifyChanged();
      return titleChanged;
    }
    if (existing > 0) _entries.removeAt(existing);
    _entries.insert(
      0,
      BrowserHistoryEntry(
        url: normalized,
        title: nextTitle,
        visitedAt: timestamp,
      ),
    );
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
    _notifyChanged();
    return true;
  }

  /// 页面标题晚于 `onLoadStart` 到达，回填到已有记录上。
  bool updateTitle(String url, String title) {
    final normalized = normalizeUrl(url);
    final trimmed = title.trim();
    if (normalized == null || trimmed.isEmpty) return false;
    final index = _entries.indexWhere((e) => e.url == normalized);
    if (index < 0 || _entries[index].title == trimmed) return false;
    _entries[index] = _entries[index].copyWith(title: trimmed);
    _notifyChanged();
    return true;
  }

  /// 删除单条；返回是否真的删掉了。
  bool remove(String url) {
    final normalized = normalizeUrl(url);
    if (normalized == null) return false;
    final before = _entries.length;
    _entries.removeWhere((e) => e.url == normalized);
    if (_entries.length == before) return false;
    _notifyChanged();
    return true;
  }

  /// 清空全部；返回是否真的有内容被清掉。
  bool clear() {
    if (_entries.isEmpty) return false;
    _entries.clear();
    _notifyChanged();
    return true;
  }

  void _notifyChanged() {
    onChanged?.call(entries);
    notifyListeners();
  }

  /// 只放行网页地址，避免把空文档/本地文件塞进历史。
  static String? normalizeUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    return uri.toString();
  }
}
