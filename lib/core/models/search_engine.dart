import 'package:flutter/foundation.dart';

/// 内置浏览器默认搜索引擎模式（默认 Google）。
enum SearchEngineMode {
  google('google', 'Google'),
  duckduckgo('duckduckgo', 'DuckDuckGo'),
  startpage('startpage', 'Startpage'),
  bing('bing', 'Bing'),
  custom('custom', '自定义');

  const SearchEngineMode(this.wire, this.label);

  final String wire;
  final String label;

  static SearchEngineMode fromWire(String? raw) {
    for (final mode in values) {
      if (mode.wire == raw) return mode;
    }
    return SearchEngineMode.google;
  }
}

/// 搜索引擎配置，支持内置切换与自定义 URL 模板（`{query}` 占位符或前缀拼接）。
@immutable
class SearchEngineConfig {
  const SearchEngineConfig({
    this.mode = SearchEngineMode.google,
    this.customTemplate = '',
  });

  final SearchEngineMode mode;
  final String customTemplate;

  static const String googlePrefix = 'https://www.google.com/search?q=';
  static const String duckDuckGoPrefix = 'https://duckduckgo.com/?q=';
  static const String startpagePrefix = 'https://www.startpage.com/do/search?query=';
  static const String bingPrefix = 'https://www.bing.com/search?q=';

  /// 根据搜索关键词生成最终检索 URL。
  String buildSearchUrl(String query, {required bool desktopUa}) {
    final encoded = Uri.encodeComponent(query);
    switch (mode) {
      case SearchEngineMode.google:
        return '$googlePrefix$encoded';
      case SearchEngineMode.duckduckgo:
        return '$duckDuckGoPrefix$encoded';
      case SearchEngineMode.startpage:
        return '$startpagePrefix$encoded';
      case SearchEngineMode.bing:
        return '$bingPrefix$encoded';
      case SearchEngineMode.custom:
        final tpl = customTemplate.trim();
        final uri = Uri.tryParse(tpl.replaceAll('{query}', 'test'));
        if (tpl.isEmpty ||
            uri == null ||
            (uri.scheme != 'http' && uri.scheme != 'https') ||
            uri.host.isEmpty) {
          return '$googlePrefix$encoded';
        }
        if (tpl.contains('{query}')) {
          return tpl.replaceAll('{query}', encoded);
        }
        return '$tpl$encoded';
    }
  }

  SearchEngineConfig copyWith({
    SearchEngineMode? mode,
    String? customTemplate,
  }) =>
      SearchEngineConfig(
        mode: mode ?? this.mode,
        customTemplate: customTemplate ?? this.customTemplate,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchEngineConfig &&
          mode == other.mode &&
          customTemplate == other.customTemplate;

  @override
  int get hashCode => Object.hash(mode, customTemplate);
}
