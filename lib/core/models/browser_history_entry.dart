import 'dart:convert';

/// 一条浏览记录（纯数据，可 JSON 编解码，便于 [AppSettingsStore] 持久化）。
///
/// `url` 为规范化后的完整地址；同一条记录只保留最近一次访问时间，
/// 去重与长度上限由 `BrowserHistoryLog` 负责。
class BrowserHistoryEntry {
  const BrowserHistoryEntry({
    required this.url,
    this.title = '',
    required this.visitedAt,
  });

  final String url;
  final String title;

  /// 最近一次访问时间（毫秒时间戳）。
  final int visitedAt;

  /// 标题为空时退回域名——移动站大量页面标题取不到，列表里不能留空行。
  String get displayTitle {
    final trimmed = title.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final host = hostLabel;
    return host.isEmpty ? url : host;
  }

  String get hostLabel => Uri.tryParse(url)?.host ?? '';

  BrowserHistoryEntry copyWith({String? title, int? visitedAt}) {
    return BrowserHistoryEntry(
      url: url,
      title: title ?? this.title,
      visitedAt: visitedAt ?? this.visitedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'url': url,
        'title': title,
        'visitedAt': visitedAt,
      };

  static BrowserHistoryEntry? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final url = raw['url']?.toString().trim() ?? '';
    if (url.isEmpty) return null;
    final visitedAt = raw['visitedAt'];
    return BrowserHistoryEntry(
      url: url,
      title: raw['title']?.toString() ?? '',
      visitedAt: visitedAt is int ? visitedAt : int.tryParse('$visitedAt') ?? 0,
    );
  }

  static List<BrowserHistoryEntry> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .map(BrowserHistoryEntry.fromMap)
          .whereType<BrowserHistoryEntry>()
          .toList();
    } on FormatException {
      return const [];
    }
  }

  static String encodeList(List<BrowserHistoryEntry> entries) =>
      jsonEncode(entries.map((e) => e.toMap()).toList());
}
