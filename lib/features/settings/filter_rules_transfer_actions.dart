import 'package:flutter/material.dart';
import 'package:litedl/core/gateway/text_document_gateway.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/settings/filter_rules_transfer.dart';

Future<void> exportFilterRules(
  BuildContext context,
  DownloadsController controller,
) async {
  try {
    final saved = await saveTextDocument(
      fileName: 'LiteDL-filter-rules.json',
      content: FilterRulesTransfer.encode(
        controller.blacklist,
        controller.whitelist,
      ),
    );
    if (saved && context.mounted) _showNotice(context, '规则 JSON 已导出');
  } on Object catch (error) {
    if (context.mounted) _showNotice(context, '导出失败：$error');
  }
}

Future<void> importFilterRules(
  BuildContext context,
  DownloadsController controller,
) async {
  try {
    final document = await openTextDocument();
    if (document == null || !context.mounted) return;
    final rules = FilterRulesTransfer.decode(document['content']!);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('导入嗅探规则'),
        content: Text(
          '将用文件中的 ${rules.$1.length} 条黑名单与 '
          '${rules.$2.length} 条白名单替换当前规则。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('导入并替换'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await controller.replaceFilterRules(
      blacklist: rules.$1,
      whitelist: rules.$2,
    );
    if (context.mounted) {
      _showNotice(context, '已导入 ${rules.$1.length + rules.$2.length} 条规则');
    }
  } on Object catch (error) {
    if (context.mounted) _showNotice(context, '导入失败：$error');
  }
}

Future<void> loadAdvertisingRulePreset(
  BuildContext context,
  DownloadsController controller,
) async {
  final count = await controller.addAdvertisingRulePreset();
  if (!context.mounted) return;
  _showNotice(
    context,
    count == 0 ? '广告预设已存在' : '已添加 $count 条广告屏蔽规则',
  );
}

void _showNotice(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
      ?.showSnackBar(SnackBar(content: Text(message)));
}
