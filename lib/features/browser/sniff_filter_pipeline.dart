import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/browser/sniff_media_rules.dart';

/// 过滤计算结果：可见列表 + 被规则隐藏的数量 + 被判定为无效流而隐藏的数量。
class SniffFilterResult {
  const SniffFilterResult({
    required this.visible,
    required this.filteredCount,
    this.invalidCount = 0,
  });

  final List<SniffItem> visible;
  final int filteredCount;
  final int invalidCount;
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

  /// 探测失败、DRM 或加密的流无法正常下载，直接视为无效并不再展示。
  static bool isInvalid(SniffItem item) {
    if (item.probing) return false;
    if (item.probeError != null) return true;
    final summary = item.summary;
    return summary != null && (summary.isDrm || summary.isEncrypted);
  }

  /// 可搜索文本：原始/解码后的 URL、解码文件名、来源页地址与真实标题。
  static String _haystack(SniffItem item) {
    final decodedUrl = _decode(item.url);
    return '${item.url}\n$decodedUrl\n${item.fileName}\n${item.pageTitle}\n${item.pageName}'
        .toLowerCase();
  }

  static String _decode(String value) {
    try {
      return Uri.decodeFull(value);
    } catch (_) {
      return value;
    }
  }

  static bool _matches(SniffItem item, String keyword) =>
      _haystack(item).contains(keyword.toLowerCase());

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
    var invalidCount = 0;
    final visible = <SniffItem>[];
    for (final item in items) {
      // 第零步：无效/不完整流（探测失败、DRM、加密）直接隐藏，规则与搜索都不再作用。
      if (isInvalid(item)) {
        invalidCount++;
        continue;
      }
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
      if (trimmedSearch.isNotEmpty && !_matches(item, trimmedSearch)) continue;
      visible.add(item);
    }
    return SniffFilterResult(
      visible: visible,
      filteredCount: filteredCount,
      invalidCount: invalidCount,
    );
  }
}