import 'package:flutter/services.dart';

const _textDocumentChannel = MethodChannel('com.litedl.app/engine');

/// Android SAF text document access used for rule backups and subtitle files.
Future<Map<String, String>?> openTextDocument() async {
  final result = await _textDocumentChannel.invokeMapMethod<String, dynamic>(
    'openTextDocument',
  );
  if (result == null) return null;
  return {
    'name': result['name'] as String? ?? '',
    'content': result['content'] as String? ?? '',
  };
}

Future<bool> saveTextDocument({
  required String fileName,
  required String content,
}) async {
  return await _textDocumentChannel.invokeMethod<bool>('saveTextDocument', {
        'fileName': fileName,
        'content': content,
      }) ??
      false;
}
