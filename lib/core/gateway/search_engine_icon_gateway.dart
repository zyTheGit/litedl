import 'package:flutter/services.dart';

const MethodChannel _channel = MethodChannel('com.litedl.app/engine');

/// 调起系统选图器选择自定义搜索引擎图标，返回应用私有目录中的本地路径；
/// 用户取消返回 null。
Future<String?> pickSearchEngineIcon() async {
  final path = await _channel.invokeMethod<String>('pickSearchEngineIcon');
  if (path == null || path.trim().isEmpty) return null;
  return path.trim();
}
