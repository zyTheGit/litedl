import 'package:flutter/material.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 搜索引擎选择与自定义模板设置行（支持 Google / DuckDuckGo / Startpage / Bing / 自定义）。
class SearchEngineRow extends StatefulWidget {
  const SearchEngineRow({
    super.key,
    required this.config,
    required this.onChanged,
    this.onCommitted,
  });

  final SearchEngineConfig config;
  final ValueChanged<SearchEngineConfig> onChanged;
  final VoidCallback? onCommitted;

  @override
  State<SearchEngineRow> createState() => _SearchEngineRowState();
}

class _SearchEngineRowState extends State<SearchEngineRow> {
  late final TextEditingController _customCtrl =
      TextEditingController(text: widget.config.customTemplate);

  @override
  void didUpdateWidget(covariant SearchEngineRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.customTemplate != widget.config.customTemplate &&
        _customCtrl.text != widget.config.customTemplate) {
      _customCtrl.text = widget.config.customTemplate;
    }
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  void _applyCustom() {
    widget.onChanged(
      widget.config.copyWith(
        mode: SearchEngineMode.custom,
        customTemplate: _customCtrl.text.trim(),
      ),
    );
    widget.onCommitted?.call();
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
            '地址栏输入关键词时使用，自定义支持 {query} 占位符',
            style: AppTypography.meta.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in SearchEngineMode.values)
                _EngineOptionChip(
                  label: m.label,
                  selected: widget.config.mode == m,
                  onTap: () {
                    widget.onChanged(
                      widget.config.copyWith(
                        mode: m,
                        customTemplate: _customCtrl.text.trim(),
                      ),
                    );
                    if (m != SearchEngineMode.custom) {
                      widget.onCommitted?.call();
                    }
                  },
                ),
            ],
          ),
          if (widget.config.mode == SearchEngineMode.custom) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('customSearchEngineInput'),
                    controller: _customCtrl,
                    maxLines: 1,
                    onSubmitted: (_) => _applyCustom(),
                    style: AppTypography.body.copyWith(color: colors.textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'https://duckduckgo.com/?q={query}',
                      hintStyle:
                          AppTypography.meta.copyWith(color: colors.textMuted),
                      filled: true,
                      fillColor: colors.bgSecondary,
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
                    key: const Key('saveCustomSearchEngineBtn'),
                    onPressed: _applyCustom,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: colors.bgSecondary,
                      side: BorderSide(color: colors.borderHairline),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      '保存',
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.metaSemiBold
                          .copyWith(color: colors.textPrimary),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _EngineOptionChip extends StatelessWidget {
  const _EngineOptionChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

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
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: AppTypography.metaSemiBold.copyWith(
            color: selected ? colors.accent : colors.textPrimary,
          ),
        ),
      ),
    );
  }
}
