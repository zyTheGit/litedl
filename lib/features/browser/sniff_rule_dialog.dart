import 'package:flutter/material.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 弹出「新增黑/白名单关键字」对话框并持久化到 [DownloadsController] 规则存储。
Future<void> showAddRuleDialog(
  BuildContext context, {
  required bool isBlacklist,
  required DownloadsController downloads,
}) async {
  final colors = context.appColors;
  final input = TextEditingController();
  final keyword = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: colors.bgSurface,
      title: Text(
        isBlacklist ? '新增排除关键字' : '新增包含关键字',
        style: AppTypography.title.copyWith(color: colors.textPrimary),
      ),
      content: TextField(
        controller: input,
        autofocus: true,
        maxLines: 1,
        decoration: const InputDecoration(hintText: '如 ad / 1080 / master'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(input.text),
          child: const Text('添加'),
        ),
      ],
    ),
  );
  input.dispose();
  if (keyword == null || keyword.trim().isEmpty) return;
  await downloads.addFilterRule(isBlacklist: isBlacklist, keyword: keyword.trim());
}