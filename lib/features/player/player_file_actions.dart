import 'package:flutter/material.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';

Future<void> openPlayerFileExternally({
  required BuildContext context,
  required String source,
  required DownloadsController? controller,
  required Future<void> Function()? onOpenExternal,
}) async {
  if (onOpenExternal != null) {
    try {
      await onOpenExternal();
    } catch (_) {}
    return;
  }
  if (controller == null) return;
  try {
    await controller.openExternalPlayer(source);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未检测到可用的外部播放器')),
      );
    }
  }
}

Future<void> sharePlayerFile({
  required BuildContext context,
  required String source,
  required DownloadsController? controller,
  required Future<void> Function()? onShareFile,
}) async {
  if (onShareFile != null) {
    try {
      await onShareFile();
    } catch (_) {}
    return;
  }
  if (controller == null) return;
  try {
    await controller.shareFile(source);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('分享失败')),
      );
    }
  }
}
