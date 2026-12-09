import 'package:flutter/material.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/downloads/task_sheet.dart';
import 'package:litedl/features/player/inline_video_preview.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 第二层在线试播预览弹窗（居中模态）。
///
/// 顶部提示已透传当前网页 `Referer / Cookie`，中央嵌入轻量播放器画布
/// （[InlineVideoPreview]，播放/暂停、进度条拖动、静音切换），
/// 底部「关闭」与全宽「确认并下载」（复用 `showCreateTaskSheet` 并带入请求头）。
class SniffPreviewSheet extends StatelessWidget {
  const SniffPreviewSheet({
    super.key,
    required this.item,
    required this.controller,
  });

  final SniffItem item;
  final DownloadsController controller;

  Future<void> _confirm(BuildContext context) async {
    // 先取出外层 Navigator 的 state：pop 之后本弹窗的 context 已失效，
    // 再用它 showSheet 会抛 "use of invalid context"。
    final navigator = Navigator.of(context);
    navigator.pop();
    await showCreateTaskSheet(
      navigator.context,
      controller,
      initialUrl: item.url,
      initialHeaders: item.headers,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Dialog(
      backgroundColor: colors.bgSurface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: RepaintBoundary(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 620),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '在线试播',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.title.copyWith(color: colors.textPrimary),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: AppIcon(AppIconKind.close, color: colors.textMuted),
                    color: colors.textMuted,
                    padding: const EdgeInsets.all(10),
                    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  AppIcon(AppIconKind.externalOpen,
                      size: 14, color: colors.textMuted),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '已透传当前网页 Referer / Cookie，可核验画面是否为正片',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.meta.copyWith(color: colors.textMuted),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: InlineVideoPreview(
                url: item.url,
                title: item.pageTitle.isNotEmpty ? item.pageTitle : item.fileName,
                headers: item.headers,
                variantLoader: item.summary?.multiVariant == true
                    ? () async => (await controller.probeUrl(
                          item.url,
                          headers: item.headers,
                        ))
                            .variants
                    : null,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colors.textPrimary,
                          side: BorderSide(color: colors.borderHairline),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text('关闭', maxLines: 1, softWrap: false),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: FilledButton(
                        onPressed: () => _confirm(context),
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.accent,
                          foregroundColor: colors.onAccent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text('确认并下载', maxLines: 1, softWrap: false),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 弹出居中预览弹窗。
Future<void> showSniffPreviewSheet(
  BuildContext context, {
  required DownloadsController controller,
  required SniffItem item,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => SniffPreviewSheet(item: item, controller: controller),
  );
}