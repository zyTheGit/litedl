import 'dart:convert';

import 'package:litedl/core/models/download_models.dart';

class FilterRulesTransfer {
  const FilterRulesTransfer._();

  static String encode(List<FilterRule> blacklist, List<FilterRule> whitelist) {
    return const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'blacklist': blacklist.map((rule) => rule.toMap()).toList(),
      'whitelist': whitelist.map((rule) => rule.toMap()).toList(),
    });
  }

  static (List<FilterRule>, List<FilterRule>) decode(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic> || decoded['version'] != 1) {
      throw const FormatException('不支持的规则文件版本');
    }
    return (
      _decodeList(decoded['blacklist'], 'b'),
      _decodeList(decoded['whitelist'], 'w'),
    );
  }

  static List<FilterRule> _decodeList(Object? raw, String prefix) {
    if (raw is! List) throw const FormatException('规则列表格式无效');
    final seen = <String>{};
    final ids = <String>{};
    final result = <FilterRule>[];
    for (final item in raw) {
      if (item is! Map) throw const FormatException('规则项格式无效');
      final keyword = item['keyword'] is String
          ? (item['keyword'] as String).trim()
          : '';
      if (keyword.isEmpty || !seen.add(keyword.toLowerCase())) continue;
      var id = item['id'] is String ? (item['id'] as String).trim() : '';
      if (id.isEmpty || !ids.add(id)) {
        id = '${prefix}_import_${result.length}_${keyword.hashCode}';
        ids.add(id);
      }
      result.add(FilterRule(
        id: id,
        keyword: keyword,
        enabled: item['enabled'] is bool ? item['enabled'] as bool : true,
      ));
    }
    return result;
  }
}
