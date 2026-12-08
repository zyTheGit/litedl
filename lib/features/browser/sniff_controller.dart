import 'package:flutter/foundation.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/browser/sniff_filter_pipeline.dart';
import 'package:litedl/features/browser/sniff_js_hook.dart';
import 'package:litedl/features/browser/sniff_media_rules.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';

/// 浏览器嗅探状态（ChangeNotifier）：
/// - `capture` 收口原生拦截 + JS Hook 上报，自动丢弃 .ts/.m4s 单片、按规范化 URL 去重；
/// - 第一层静默探测并发上限 ≤ [maxConcurrentProbes]；
/// - 探测完成后按「时长最长 / 体积最大」标记「推荐」的点播流；
/// - 过滤管道消费 `DownloadsController` 的黑/白名单，不另建存储。
class SniffController extends ChangeNotifier {
  SniffController({
    required this.gateway,
    required this.downloads,
    this.maxConcurrentProbes = 5,
  });

  final DownloadEngineGateway gateway;
  final DownloadsController downloads;
  final int maxConcurrentProbes;

  final List<SniffItem> _items = [];
  final Map<String, int> _indexByNormalized = {};

  String _search = '';
  bool _blacklistEnabled = true;
  bool _whitelistEnabled = false;
  int _activeProbes = 0;
  final List<int> _probeQueue = [];
  /// 每次 clearAll 递增；在途 probe 回写前校验，避免写回已清空的列表。
  int _generation = 0;
  int _itemsRevision = 0;
  bool _disposed = false;

  SniffFilterResult? _cachedFilter;
  int _cachedRevision = -1;
  String? _cachedSearch;
  bool? _cachedBlEnabled;
  bool? _cachedWlEnabled;
  List<FilterRule>? _cachedBl;
  List<FilterRule>? _cachedWl;

  String get search => _search;
  bool get blacklistEnabled => _blacklistEnabled;
  bool get whitelistEnabled => _whitelistEnabled;
  bool get hasItems => _items.isNotEmpty;

  /// 缓存后的过滤结果（同版本号、同搜索词与同一规则引用时直接复用）。
  SniffFilterResult get filterResult {
    final bl = downloads.blacklist;
    final wl = downloads.whitelist;
    final cached = _cachedFilter;
    if (cached != null &&
        _cachedRevision == _itemsRevision &&
        _cachedSearch == _search &&
        _cachedBlEnabled == _blacklistEnabled &&
        _cachedWlEnabled == _whitelistEnabled &&
        identical(_cachedBl, bl) &&
        identical(_cachedWl, wl)) {
      return cached;
    }
    _cachedRevision = _itemsRevision;
    _cachedSearch = _search;
    _cachedBlEnabled = _blacklistEnabled;
    _cachedWlEnabled = _whitelistEnabled;
    _cachedBl = bl;
    _cachedWl = wl;
    final computed = SniffFilterPipeline.filter(
      items: _items,
      blacklist: bl,
      whitelist: wl,
      search: _search,
      blacklistEnabled: _blacklistEnabled,
      whitelistEnabled: _whitelistEnabled,
    );
    _cachedFilter = computed;
    return computed;
  }

  /// 已过滤后的可见列表。
  List<SniffItem> get visibleItems => filterResult.visible;

  int get filteredOutCount => filterResult.filteredCount;

  /// 原生层/JS 上报入口。落列表前按 [SniffMediaRules] 兜底：
  /// 非 HTTP(S)、`.ts/.m4s` 分片、静态资源与「无后缀且无媒体证据」的接口请求一律丢弃
  /// （否则每条 `/api/*` 都会占一个探测并发）；通过后按规范化 URL 去重。
  void capture({
    required String url,
    String pageTitle = '',
    String pageName = '',
    Map<String, String> headers = const {},
    String? mimeType,
    String? sourceType,
    bool fromMediaElement = false,
  }) {
    if (_disposed || url.isEmpty) return;
    final reason = SniffMediaRules.rejectReason(
      url,
      mimeType: mimeType,
      fromMediaElement: fromMediaElement,
    );
    if (reason != null) return;
    final norm = SniffFilterPipeline.normalizeUrl(url);
    final existingIdx = _indexByNormalized[norm];
    if (existingIdx != null) {
      final old = _items[existingIdx];
      final needsUpdate = pageTitle.isNotEmpty && pageTitle != old.pageTitle ||
          pageName.isNotEmpty && pageName != old.pageName ||
          headers.isNotEmpty;
      if (needsUpdate) {
        _items[existingIdx] = old.copyWith(
          pageTitle: pageTitle.isNotEmpty ? pageTitle : old.pageTitle,
          pageName: pageName.isNotEmpty ? pageName : old.pageName,
          headers: headers.isNotEmpty ? headers : old.headers,
        );
        _itemsRevision++;
        notifyListeners();
      }
      return;
    }
    final item = SniffItem(
      id: 'sniff_${DateTime.now().microsecondsSinceEpoch}_${_items.length}',
      url: url,
      pageTitle: pageTitle,
      pageName: pageName,
      sourceType: sourceType ?? inferSourceTypeFromUrl(url),
      headers: headers,
      probing: true,
      capturedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _items.add(item);
    _itemsRevision++;
    _indexByNormalized[norm] = _items.length - 1;
    _scheduleProbe(_items.length - 1);
    notifyListeners();
  }

  void setSearch(String value) {
    _search = value;
    notifyListeners();
  }

  void setBlacklistEnabled(bool value) {
    _blacklistEnabled = value;
    notifyListeners();
  }

  void setWhitelistEnabled(bool value) {
    _whitelistEnabled = value;
    notifyListeners();
  }

  /// 页面标题晚于资源捕获到达：补齐同一来源页下已捕获条目的真实标题。
  void updatePageTitle(String url, String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty || _items.isEmpty) return;
    final norm = SniffFilterPipeline.normalizeUrl(url);
    var changed = false;
    for (var i = 0; i < _items.length; i++) {
      final item = _items[i];
      if (item.pageName == trimmed) continue;
      if (SniffFilterPipeline.normalizeUrl(item.pageTitle) != norm) continue;
      _items[i] = item.copyWith(pageName: trimmed);
      changed = true;
    }
    if (changed) {
      _itemsRevision++;
      notifyListeners();
    }
  }

  void clearAll() {
    if (_items.isEmpty && _probeQueue.isEmpty && _activeProbes == 0) return;
    _generation++;
    _items.clear();
    _itemsRevision++;
    _indexByNormalized.clear();
    _probeQueue.clear();
    notifyListeners();
  }

  /// 新页面开始加载：清空上一页候选，但保留 URL 与新页面一致的条目。
  ///
  /// 主框架本身就是媒体时（直链 m3u8/mp4），WebView 的拦截回调可能早于
  /// onLoadStart；若无条件清空会把刚到的新页面条目误删。保留的条目作废在途
  /// 探测后重新排队，保证探测结果仍能回写。
  void startPage(String url) {
    final norm = SniffFilterPipeline.normalizeUrl(url);
    final kept = <SniffItem>[];
    for (final item in _items) {
      if (SniffFilterPipeline.normalizeUrl(item.url) != norm) continue;
      kept.add(SniffItem(
        id: item.id,
        url: item.url,
        pageTitle: item.pageTitle,
        pageName: item.pageName,
        sourceType: item.sourceType,
        headers: item.headers,
        probing: true,
        capturedAt: item.capturedAt,
      ));
    }
    _generation++;
    _items
      ..clear()
      ..addAll(kept);
    _indexByNormalized.clear();
    for (var i = 0; i < _items.length; i++) {
      _indexByNormalized[SniffFilterPipeline.normalizeUrl(_items[i].url)] = i;
    }
    _probeQueue.clear();
    for (var i = 0; i < _items.length; i++) {
      _scheduleProbe(i);
    }
    _itemsRevision++;
    notifyListeners();
  }

  // ------------------------------------------------------------------
  // 第一层静默探测（并发 ≤ maxConcurrentProbes）
  // ------------------------------------------------------------------

  void _scheduleProbe(int index) {
    if (_activeProbes < maxConcurrentProbes) {
      _startProbe(index);
    } else {
      _probeQueue.add(index);
    }
  }

  Future<void> _startProbe(int index) async {
    if (_disposed || index < 0 || index >= _items.length) return;
    final generation = _generation;
    _activeProbes++;
    final item = _items[index];
    try {
      final summary = await gateway.probeSniffSummary(
        item.url,
        headers: item.headers,
      );
      if (_disposed || generation != _generation || index >= _items.length) return;
      _items[index] = _items[index].copyWith(
        summary: summary,
        probing: false,
        probeError: null,
      );
      _itemsRevision++;
    } catch (e) {
      if (_disposed || generation != _generation || index >= _items.length) return;
      _items[index] = _items[index].copyWith(
        probing: false,
        probeError: '$e',
      );
      _itemsRevision++;
    } finally {
      _activeProbes--;
      // 不按 generation 拦队列：换页时旧探测仍在飞行，新页面保留条目的
      // 重探测可能排在它们后面，须由先完成的旧探测接力启动。
      if (!_disposed && _probeQueue.isNotEmpty) {
        _startProbe(_probeQueue.removeAt(0));
      }
      _recomputeRecommendation();
      notifyListeners();
    }
  }

  /// 标记「时长最长或体积最大的点播流」为推荐；无点播流则全部不标记。
  void _recomputeRecommendation() {
    var bestIdx = -1;
    double bestDuration = -1;
    int bestBytes = -1;
    for (var i = 0; i < _items.length; i++) {
      final s = _items[i].summary;
      if (s == null || s.isLive) continue;
      if (s.durationSec > bestDuration) {
        bestDuration = s.durationSec;
        bestBytes = s.totalBytes;
        bestIdx = i;
      } else if (s.durationSec == bestDuration && s.totalBytes > bestBytes) {
        bestBytes = s.totalBytes;
        bestIdx = i;
      }
    }
    for (var i = 0; i < _items.length; i++) {
      if (_items[i].isRecommended != (i == bestIdx)) {
        _items[i] = _items[i].copyWith(isRecommended: i == bestIdx);
        _itemsRevision++;
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _probeQueue.clear();
    super.dispose();
  }
}