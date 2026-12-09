import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 下载列表搜索栏：支持关键词过滤、快速清除与切换多选模式。
class DownloadsSearchBar extends StatefulWidget {
  const DownloadsSearchBar({
    super.key,
    required this.onChanged,
    required this.onToggleMultiSelect,
    this.initialQuery = '',
    this.isMultiSelectMode = false,
    this.hintText = '搜索任务名称或链接',
  });

  final ValueChanged<String> onChanged;
  final VoidCallback onToggleMultiSelect;
  final String initialQuery;
  final bool isMultiSelectMode;
  final String hintText;

  @override
  State<DownloadsSearchBar> createState() => _DownloadsSearchBarState();
}

class _DownloadsSearchBarState extends State<DownloadsSearchBar> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialQuery,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _clear() {
    _controller.clear();
    widget.onChanged('');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final hasQuery = _controller.text.isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border(bottom: BorderSide(color: colors.borderHairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const Key('downloadsSearchInput'),
              controller: _controller,
              onChanged: (value) {
                widget.onChanged(value);
                setState(() {});
              },
              style: AppTypography.body.copyWith(color: colors.textPrimary),
              decoration: InputDecoration(
                isDense: true,
                hintText: widget.hintText,
                hintStyle: AppTypography.meta.copyWith(color: colors.textMuted),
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
                suffixIcon: hasQuery
                    ? IconButton(
                        key: const Key('downloadsSearchClearBtn'),
                        onPressed: _clear,
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        icon: AppIcon(
                          AppIconKind.close,
                          size: 16,
                          color: colors.textMuted,
                        ),
                      )
                    : null,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 44,
            child: OutlinedButton(
              key: const Key('downloadsMultiSelectToggleBtn'),
              onPressed: widget.onToggleMultiSelect,
              style: OutlinedButton.styleFrom(
                backgroundColor: widget.isMultiSelectMode
                    ? colors.accentSoft
                    : colors.bgSecondary,
                side: BorderSide(
                  color: widget.isMultiSelectMode
                      ? colors.accent
                      : colors.borderHairline,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                widget.isMultiSelectMode ? '完成' : '多选',
                maxLines: 1,
                softWrap: false,
                style: AppTypography.metaSemiBold.copyWith(
                  color: widget.isMultiSelectMode
                      ? colors.accent
                      : colors.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 多选模式批量操作栏：全选/取消全选 + 批量暂停/继续/重试/删除。
class DownloadsMultiSelectBar extends StatelessWidget {
  const DownloadsMultiSelectBar({
    super.key,
    required this.selectedCount,
    required this.totalCount,
    required this.onSelectAll,
    required this.onClearSelection,
    required this.onPauseSelected,
    required this.onResumeSelected,
    required this.onRetrySelected,
    required this.onDeleteSelected,
  });

  final int selectedCount;
  final int totalCount;
  final VoidCallback onSelectAll;
  final VoidCallback onClearSelection;
  final VoidCallback onPauseSelected;
  final VoidCallback onResumeSelected;
  final VoidCallback onRetrySelected;
  final VoidCallback onDeleteSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final hasSelection = selectedCount > 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border(bottom: BorderSide(color: colors.borderHairline)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SelectionHeaderRow(
            selectedCount: selectedCount,
            totalCount: totalCount,
            onSelectAll: totalCount > 0 ? onSelectAll : null,
            onClearSelection: hasSelection ? onClearSelection : null,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _BatchActionButton(
                key: const Key('multiPauseBtn'),
                icon: AppIconKind.pause,
                label: '批量暂停',
                enabled: hasSelection,
                onTap: onPauseSelected,
              ),
              _BatchActionButton(
                key: const Key('multiResumeBtn'),
                icon: AppIconKind.play,
                label: '批量继续',
                enabled: hasSelection,
                onTap: onResumeSelected,
              ),
              _BatchActionButton(
                key: const Key('multiRetryBtn'),
                icon: AppIconKind.retry,
                label: '批量重试',
                enabled: hasSelection,
                onTap: onRetrySelected,
              ),
              _BatchActionButton(
                key: const Key('multiDeleteBtn'),
                icon: AppIconKind.trash,
                label: '批量删除',
                enabled: hasSelection,
                destructive: true,
                onTap: onDeleteSelected,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SelectionHeaderRow extends StatelessWidget {
  const _SelectionHeaderRow({
    required this.selectedCount,
    required this.totalCount,
    required this.onSelectAll,
    required this.onClearSelection,
  });

  final int selectedCount;
  final int totalCount;
  final VoidCallback? onSelectAll;
  final VoidCallback? onClearSelection;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Row(
      children: [
        Expanded(
          child: Text(
            '已选 $selectedCount / $totalCount 项',
            key: const Key('multiSelectSummaryText'),
            style: AppTypography.tabular(
              AppTypography.metaMedium.copyWith(color: colors.textMuted),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: TextButton(
            key: const Key('multiSelectAllBtn'),
            onPressed: onSelectAll,
            child: Text(
              '全选',
              maxLines: 1,
              softWrap: false,
              style: AppTypography.metaSemiBold.copyWith(color: colors.accent),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 44,
          child: TextButton(
            key: const Key('multiClearSelectBtn'),
            onPressed: onClearSelection,
            child: Text(
              '取消全选',
              maxLines: 1,
              softWrap: false,
              style: AppTypography.metaSemiBold.copyWith(
                color: onClearSelection != null
                    ? colors.textPrimary
                    : colors.textMuted,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BatchActionButton extends StatelessWidget {
  const _BatchActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
    this.destructive = false,
  });

  final AppIconKind icon;
  final String label;
  final bool enabled;
  final bool destructive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final fg = !enabled
        ? colors.textMuted
        : destructive
            ? colors.statusError
            : colors.textPrimary;
    return SizedBox(
      height: 44,
      child: OutlinedButton.icon(
        onPressed: enabled ? onTap : null,
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.bgSecondary,
          side: BorderSide(color: colors.borderHairline),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        icon: AppIcon(icon, size: 15, color: fg),
        label: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: AppTypography.metaSemiBold.copyWith(color: fg),
        ),
      ),
    );
  }
}
