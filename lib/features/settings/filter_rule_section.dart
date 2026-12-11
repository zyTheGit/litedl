import 'package:flutter/material.dart';

import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';
import 'package:litedl/shared/widgets/app_toggle.dart';

/// 嗅探过滤规则编辑器：标题 + 规则计数 + 规则行（紧凑开关/删除）+ 新增输入行。
///
/// 从 `settings_page.dart` 抽出，避免大文件继续堆叠；行为与状态仍由
/// `DownloadsController` 持有，本组件只负责呈现与回调。
class FilterRuleSection extends StatefulWidget {
  const FilterRuleSection({
    super.key,
    required this.title,
    required this.hintText,
    required this.emptyHint,
    required this.rules,
    required this.inputController,
    required this.onAdd,
    required this.onToggle,
    required this.onDelete,
  });

  final String title;
  final String hintText;
  final String emptyHint;
  final List<FilterRule> rules;
  final TextEditingController inputController;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onToggle;
  final ValueChanged<String> onDelete;

  @override
  State<FilterRuleSection> createState() => _FilterRuleSectionState();
}

class _FilterRuleSectionState extends State<FilterRuleSection> {
  bool _expanded = false;

  String get _countLabel {
    if (widget.rules.isEmpty) return '';
    final enabled = widget.rules.where((r) => r.enabled).length;
    return '${widget.rules.length} 条 · $enabled 启用';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final visibleCount = _expanded ? widget.rules.length : 3;
    return Padding(
      // 右侧留 0：行尾删除按钮 48 命中盒内含 16 内边距，图标右缘正好落在 16 网格。
      padding: const EdgeInsets.fromLTRB(16, 14, 0, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: AppTypography.bodyMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                if (_countLabel.isNotEmpty)
                  Text(
                    _countLabel,
                    style: AppTypography.tabular(
                      AppTypography.meta.copyWith(color: colors.textMuted),
                    ),
                  ),
              ],
            ),
          ),
          if (widget.rules.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 16, 2),
              child: Text(
                widget.emptyHint,
                style: AppTypography.meta.copyWith(color: colors.textMuted),
              ),
            )
          else
            for (
              var i = 0;
              i < visibleCount && i < widget.rules.length;
              i++
            ) ...[
              if (i > 0) Divider(height: 1, color: colors.borderHairline),
              _RuleRow(
                rule: widget.rules[i],
                onToggle: () => widget.onToggle(widget.rules[i].id),
                onDelete: () => widget.onDelete(widget.rules[i].id),
              ),
            ],
          if (widget.rules.length > 3)
            TextButton(
              onPressed: () => setState(() => _expanded = !_expanded),
              child: Text(
                _expanded ? '收起' : '展开其余 ${widget.rules.length - 3} 条',
              ),
            ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: widget.inputController,
                    textInputAction: TextInputAction.done,
                    onSubmitted: widget.onAdd,
                    style: AppTypography.body.copyWith(
                      color: colors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: widget.hintText,
                      hintStyle: AppTypography.meta.copyWith(
                        color: colors.textMuted,
                      ),
                      filled: true,
                      fillColor: colors.bgSecondary,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: colors.borderHairline),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: colors.borderHairline),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: colors.accent),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    onPressed: () => widget.onAdd(widget.inputController.text),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: colors.bgSecondary,
                      side: BorderSide(color: colors.borderHairline),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      '添加',
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.metaSemiBold.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RuleRow extends StatelessWidget {
  const _RuleRow({
    required this.rule,
    required this.onToggle,
    required this.onDelete,
  });

  final FilterRule rule;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          Expanded(
            child: Text(
              rule.keyword,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.body.copyWith(
                color: rule.enabled ? colors.textPrimary : colors.textMuted,
              ),
            ),
          ),
          AppToggle(
            value: rule.enabled,
            onChanged: (_) => onToggle(),
            semanticLabel: rule.keyword,
          ),
          IconButton(
            tooltip: '删除规则',
            onPressed: onDelete,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            style: IconButton.styleFrom(overlayColor: colors.bgSecondary),
            icon: AppIcon(AppIconKind.trash, size: 16, color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}
