import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/downloads/task_sheet.dart';

class ClipboardVideoLinkDetector {
  String? _lastClipboardLink;

  Future<void> check(BuildContext context, DownloadsController controller) async {
    if (!controller.clipboardLinkDetection || controller.appLockEnabled) return;
    try {
      final raw = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
      final uri = raw == null ? null : Uri.tryParse(raw);
      final extension = uri?.path.toLowerCase() ?? '';
      if (uri == null ||
          !{'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
          uri.host.isEmpty ||
          !['.m3u8', '.mp4', '.mkv'].any(extension.endsWith) ||
          raw == _lastClipboardLink ||
          !context.mounted) {
        return;
      }
      _lastClipboardLink = raw;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('检测到剪贴板中的视频链接'),
            action: SnackBarAction(
              label: '新建任务',
              onPressed: () => showCreateTaskSheet(
                context,
                controller,
                initialUrl: raw,
              ),
            ),
            duration: const Duration(seconds: 6),
          ),
        );
    } on Object {
      // 剪贴板在系统不允许读取时静默跳过。
    }
  }
}
