import 'package:flutter/material.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:litedl/features/browser/custom_search_engine_dialog.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/search_engine_icon.dart';

/// 搜索引擎选择设置行（支持 Google / DuckDuckGo / Startpage / Bing / 自定义）。
///
/// 「自定义」入口始终保留，点击打开新增/编辑弹框，支持名称、模板与上传图标。
class SearchEngineRow extends StatelessWidget {
  const SearchEngineRow({
    super.key,
    required this.config,
    required this.onChanged,
    this.onCommitted,
    this.pickIcon,
  });

  final SearchEngineConfig config;
  final ValueChanged<SearchEngineConfig> onChanged;
  final VoidCallback? onCommitted;
  final SearchEngineIconPicker? pickIcon;

  Future<void> _editCustom(BuildContext context) async {
    final result = await showCustomSearchEngineDialog(
      context,
      initial: config,
      pickIcon: pickIcon,
    );
    if (result == null || result == config) return;
    onChanged(result);
    onCommitted?.call();
  }

  void _selectBuiltIn(SearchEngineMode mode) {
    if (mode != config.mode) {
      onChanged(config.copyWith(mode: mode));
    }
    onCommitted?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '默认搜索引擎',
            style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            '地址栏输入关键词时使用，自定义支持 {query} 占位符与上传图标',
            style: AppTypography.meta.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mode in SearchEngineMode.values)
                _EngineOptionChip(
                  config: config.copyWith(mode: mode),
                  label: mode.label,
                  selected: config.mode == mode,
                  onTap: mode == SearchEngineMode.custom
                      ? () => _editCustom(context)
                      : () => _selectBuiltIn(mode),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EngineOptionChip extends StatelessWidget {
  const _EngineOptionChip({
    required this.config,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final SearchEngineConfig config;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SizedBox(
      height: 40,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          backgroundColor: selected ? colors.accentSoft : colors.bgSecondary,
          side: BorderSide(
            color: selected ? colors.accent : colors.borderHairline,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SearchEngineIcon(config: config, size: 16),
            const SizedBox(width: 6),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: AppTypography.metaSemiBold.copyWith(
                color: selected ? colors.accent : colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
