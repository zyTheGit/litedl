import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/browser/sniff_media_rules.dart';

/// 过滤计算结果：可见列表 + 被规则隐藏的数量。
class SniffFilterResult {
  const SniffFilterResult({required this.visible, required this.filteredCount});

  final List<SniffItem> visible;
  final int filteredCount;
}

/// 纯 Dart 关键字过滤管道（无状态、可单测）：
/// `原始嗅探流 → 启用的黑名单 → 启用的白名单 → 顶部实时搜索`
///
/// 规则与 UI 层共享 [FilterRule]（黑白名单均来自 `DownloadsController`，
/// 绝不另建一套存储）。
class SniffFilterPipeline {
  const SniffFilterPipeline._();

  /// 规范化 URL 用于去重：小写 scheme/host、去 fragment、保留 path+query。
  static String normalizeUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return url.toLowerCase();
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final path = uri.path.isEmpty ? '' : uri.path;
    return uri.hasQuery ? '$scheme://$host$path?${uri.query}' : '$scheme://$host$path';
  }

  /// 是否为单分片地址（.ts / .m4s），应自动丢弃避免列表噪音。
  /// 后缀集合统一取自 [SniffMediaRules]，与 JS/原生准入口径保持一致。
  static bool isSegmentUrl(String url) =>
      SniffMediaRules.segmentExtensions.contains(SniffMediaRules.extensionOf(url));

  static bool _matches(SniffItem item, String keyword) {
    final k = keyword.toLowerCase();
    return item.url.toLowerCase().contains(k) ||
        item.pageTitle.toLowerCase().contains(k) ||
        item.fileName.toLowerCase().contains(k);
  }

  static SniffFilterResult filter({
    required List<SniffItem> items,
    required List<FilterRule> blacklist,
    required List<FilterRule> whitelist,
    String search = '',
    bool blacklistEnabled = true,
    bool whitelistEnabled = false,
  }) {
    final activeBlack = blacklistEnabled
        ? blacklist.where((r) => r.enabled).map((r) => r.keyword).toList()
        : const <String>[];
    final activeWhite = whitelistEnabled
        ? whitelist.where((r) => r.enabled).map((r) => r.keyword).toList()
        : const <String>[];
    final trimmedSearch = search.trim().toLowerCase();

    var filteredCount = 0;
    final visible = <SniffItem>[];
    for (final item in items) {
      // 第一步：启用的黑名单
      if (activeBlack.isNotEmpty && activeBlack.any((k) => _matches(item, k))) {
        filteredCount++;
        continue;
      }
      // 第二步：启用的白名单（仅有规则时才生效，空白名单视为不过滤）
      if (activeWhite.isNotEmpty && !activeWhite.any((k) => _matches(item, k))) {
        filteredCount++;
        continue;
      }
      // 第三步：顶部实时搜索
      if (trimmedSearch.isNotEmpty) {
        final hit = item.url.toLowerCase().contains(trimmedSearch) ||
            item.pageTitle.toLowerCase().contains(trimmedSearch) ||
            item.fileName.toLowerCase().contains(trimmedSearch);
        if (!hit) continue;
      }
      visible.add(item);
    }
    return SniffFilterResult(visible: visible, filteredCount: filteredCount);
  }
}