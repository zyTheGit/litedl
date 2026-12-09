import 'package:flutter/material.dart';

import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 跨站弹窗「加黑此域名」的落点：预填域名、可改关键字后再确认。
Future<String?> showBlockDomainSheet(
  BuildContext context, {
  required String defaultKeyword,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _BlockDomainSheet(initialKeyword: defaultKeyword),
  );
}

/// 写入嗅探黑名单（与设置页同一份存储与去重逻辑），并给出轻量反馈。
Future<void> blockDomainKeyword(
  BuildContext context,
  DownloadsController controller,
  String keyword,
) async {
  await controller.addFilterRule(isBlacklist: true, keyword: keyword);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('已加入嗅探黑名单：$keyword'),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

class _BlockDomainSheet extends StatefulWidget {
  const _BlockDomainSheet({required this.initialKeyword});

  final String initialKeyword;

  @override
  State<_BlockDomainSheet> createState() => _BlockDomainSheetState();
}

class _BlockDomainSheetState extends State<_BlockDomainSheet> {
  late final TextEditingController _keyword =
      TextEditingController(text: widget.initialKeyword);

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _keyword.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SafeArea(
      top: false,
      child: Container(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        decoration: BoxDecoration(
          color: colors.bgSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          border: Border.all(color: colors.borderHairline),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(AppIconKind.ban, size: 20, color: colors.statusError),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '加入嗅探黑名单',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.title.copyWith(color: colors.textPrimary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '命中该域名的跨站跳转将自动静默拦截，且不再出现在嗅探列表，可在「设置 · 嗅探」中随时增删改。',
              style: AppTypography.meta.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _keyword,
              autofocus: true,
              maxLines: 1,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              style: AppTypography.body.copyWith(color: colors.textPrimary),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                filled: true,
                fillColor: colors.bgSecondary,
                hintText: '域名或关键字',
                hintStyle: AppTypography.body.copyWith(color: colors.textMuted),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: colors.borderHairline),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: colors.borderHairline),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: colors.accent),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: colors.bgSecondary,
                      side: BorderSide(color: colors.borderHairline),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: Text(
                      '取消',
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.metaSemiBold.copyWith(color: colors.textPrimary),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 44,
                  child: FilledButton(
                    onPressed: _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.onAccent,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: Text(
                      '加入黑名单',
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.metaSemiBold.copyWith(color: colors.onAccent),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
