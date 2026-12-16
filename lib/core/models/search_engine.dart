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

  /// 地址栏聚焦态下拉按钮的紧凑名称：避免长名称挤压输入区宽度。
  String get shortLabel => switch (this) {
    SearchEngineMode.google => 'Google',
    SearchEngineMode.duckduckgo => 'DDG',
    SearchEngineMode.startpage => 'Startpage',
    SearchEngineMode.bing => 'Bing',
    SearchEngineMode.custom => '自定义',
  };

  static SearchEngineMode fromWire(String? raw) {
    for (final mode in values) {
      if (mode.wire == raw) return mode;
    }
    return SearchEngineMode.google;
  }
}

/// 搜索引擎配置，支持内置切换与自定义 URL 模板（`{query}` 占位符或前缀拼接）。
/// 自定义图标支持用户上传本地图片，路径为空时回退默认 globe 图标。
@immutable
class SearchEngineConfig {
  const SearchEngineConfig({
    this.mode = SearchEngineMode.google,
    this.customTemplate = '',
    this.customName = '',
    this.customIconPath = '',
  });

  final SearchEngineMode mode;
  final String customTemplate;
  final String customName;
  final String customIconPath;

  static const String googlePrefix = 'https://www.google.com/search?q=';
  static const String duckDuckGoPrefix = 'https://duckduckgo.com/?q=';
  static const String startpagePrefix =
      'https://www.startpage.com/do/search?query=';
  static const String bingPrefix = 'https://www.bing.com/search?q=';

  String get customDisplayName {
    final name = customName.trim();
    return name.isEmpty ? SearchEngineMode.custom.label : name;
  }

  /// 当前引擎在更多菜单/取消弹框等处的显示名称。
  String get activeLabel =>
      mode == SearchEngineMode.custom ? customDisplayName : mode.label;

  /// 地址栏聚焦态下拉按钮的紧凑名称：避免长名称挤压输入区宽度。
  String get activeShortLabel =>
      mode == SearchEngineMode.custom ? customDisplayName : mode.shortLabel;

  static bool isValidTemplate(String raw) {
    final tpl = raw.trim();
    if (tpl.isEmpty) return false;
    final uri = Uri.tryParse(tpl.replaceAll('{query}', 'test'));
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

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
        if (!isValidTemplate(tpl)) {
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
    String? customName,
    String? customIconPath,
  }) => SearchEngineConfig(
    mode: mode ?? this.mode,
    customTemplate: customTemplate ?? this.customTemplate,
    customName: customName ?? this.customName,
    customIconPath: customIconPath ?? this.customIconPath,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchEngineConfig &&
          mode == other.mode &&
          customTemplate == other.customTemplate &&
          customName == other.customName &&
          customIconPath == other.customIconPath;

  @override
  int get hashCode =>
      Object.hash(mode, customTemplate, customName, customIconPath);
}
