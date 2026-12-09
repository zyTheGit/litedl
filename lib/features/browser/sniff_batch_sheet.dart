import 'package:flutter/material.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';
import 'package:litedl/shared/widgets/segmented_control.dart';

/// 弹出嗅探视频批量入队底部面板。
Future<void> showSniffBatchImportSheet(
  BuildContext context, {
  required List<SniffItem> items,
  required TargetFormat defaultFormat,
  required Future<void> Function(List<SniffItem> selected, TargetFormat format)
      onConfirm,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: context.appColors.scrim,
    builder: (sheetCtx) {
      final maxHeight = MediaQuery.of(sheetCtx).size.height * 0.86;
      return Container(
        height: maxHeight,
        decoration: BoxDecoration(
          color: sheetCtx.appColors.bgSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          border: Border(
            top: BorderSide(color: sheetCtx.appColors.borderHairline),
          ),
        ),
        child: SniffBatchImportPanel(
          items: items,
          defaultFormat: defaultFormat,
          onConfirm: onConfirm,
        ),
      );
    },
  );
}

/// 嗅探批量入队面板主体。
class SniffBatchImportPanel extends StatefulWidget {
  const SniffBatchImportPanel({
    super.key,
    required this.items,
    required this.defaultFormat,
    required this.onConfirm,
  });

  final List<SniffItem> items;
  final TargetFormat defaultFormat;
  final Future<void> Function(List<SniffItem> selected, TargetFormat format)
      onConfirm;

  @override
  State<SniffBatchImportPanel> createState() => _SniffBatchImportPanelState();
}

class _SniffBatchImportPanelState extends State<SniffBatchImportPanel> {
  late final Set<String> _selectedIds;
  late TargetFormat _format;
  bool _submitting = false;

  List<SniffItem> get _selectableItems => widget.items
      .where((item) => item.summary?.isLive != true)
      .toList(growable: false);

  bool get _allSelected {
    final selectable = _selectableItems;
    return selectable.isNotEmpty &&
        selectable.every((item) => _selectedIds.contains(item.id));
  }

  List<SniffItem> get _selectedItems => widget.items
      .where((item) => _selectedIds.contains(item.id))
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    _format = widget.defaultFormat;
    _selectedIds = {
      for (final item in _selectableItems) item.id,
    };
  }

  void _toggleItem(SniffItem item) {
    if (item.summary?.isLive == true || _submitting) return;
    setState(() {
      if (!_selectedIds.remove(item.id)) {
        _selectedIds.add(item.id);
      }
    });
  }

  void _toggleSelectAll() {
    if (_submitting) return;
    setState(() {
      if (_allSelected) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(_selectableItems.map((e) => e.id));
      }
    });
  }

  void _invertSelection() {
    if (_submitting) return;
    setState(() {
      for (final item in _selectableItems) {
        if (!_selectedIds.remove(item.id)) {
          _selectedIds.add(item.id);
        }
      }
    });
  }

  Future<void> _submit() async {
    final selected = _selectedItems;
    if (selected.isEmpty || _submitting) return;
    setState(() => _submitting = true);
    try {
      await widget.onConfirm(selected, _format);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final selectedCount = _selectedItems.length;
    final hasSelectable = _selectableItems.isNotEmpty;

    return SafeArea(
      top: false,
      child: Column(
        children: [
          _buildHeader(colors, hasSelectable),
          Divider(height: 1, color: colors.borderHairline),
          Expanded(
            child: widget.items.isEmpty
                ? Center(
                    child: Text(
                      '暂无可批量下载的视频候选',
                      style: AppTypography.meta.copyWith(color: colors.textMuted),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    itemCount: widget.items.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: colors.borderHairline),
                    itemBuilder: (context, index) {
                      final item = widget.items[index];
                      return _BatchItemRow(
                        item: item,
                        selected: _selectedIds.contains(item.id),
                        onTap: () => _toggleItem(item),
                      );
                    },
                  ),
          ),
          Divider(height: 1, color: colors.borderHairline),
          _buildFooter(colors, selectedCount),
        ],
      ),
    );
  }

  Widget _buildHeader(AppColors colors, bool hasSelectable) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '批量导入 (${widget.items.length})',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              style: AppTypography.title.copyWith(color: colors.textPrimary),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 44,
            child: TextButton(
              onPressed: hasSelectable ? _toggleSelectAll : null,
              style: TextButton.styleFrom(
                foregroundColor: colors.accent,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text(
                _allSelected ? '取消全选' : '全选',
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 44,
            child: TextButton(
              onPressed: hasSelectable ? _invertSelection : null,
              style: TextButton.styleFrom(
                foregroundColor: colors.textPrimary,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: const Text('反选', maxLines: 1, softWrap: false),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: '关闭',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const AppIcon(AppIconKind.close),
            color: colors.textMuted,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(AppColors colors, int selectedCount) {
    final enabled = selectedCount > 0 && !_submitting;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '输出格式',
                style: AppTypography.bodyMedium.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SegmentedControl<TargetFormat>(
                  value: _format,
                  onChanged: (next) => setState(() => _format = next),
                  options: const [
                    SegmentOption(value: TargetFormat.mp4, label: 'MP4'),
                    SegmentOption(value: TargetFormat.mkv, label: 'MKV'),
                    SegmentOption(value: TargetFormat.ts, label: 'TS'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: enabled ? _submit : null,
              style: FilledButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: colors.onAccent,
                disabledBackgroundColor: colors.bgSecondary,
                disabledForegroundColor: colors.textMuted,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                _submitting ? '正在入队…' : '批量下载 ($selectedCount)',
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BatchItemRow extends StatelessWidget {
  const _BatchItemRow({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final SniffItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isLive = item.summary?.isLive == true;
    return InkWell(
      onTap: isLive ? null : onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              _buildCheckBox(colors, selected, isLive),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyMedium.copyWith(
                        color: isLive ? colors.textMuted : colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _buildMetaLine(item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.meta.copyWith(
                        color: isLive ? colors.statusError : colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCheckBox(AppColors colors, bool selected, bool disabled) {
    final fillColor = disabled
        ? colors.bgSecondary
        : (selected ? colors.accent : Colors.transparent);
    final borderColor = disabled
        ? colors.borderHairline
        : (selected ? colors.accent : colors.textMuted);
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor, width: 1.5),
      ),
      child: selected
          ? AppIcon(AppIconKind.check, size: 14, color: colors.onAccent)
          : null,
    );
  }

  String _buildMetaLine(SniffItem item) {
    final summary = item.summary;
    if (summary?.isLive == true) return '直播流不可批量下载';
    final parts = <String>[];
    if (item.sourceType != null && item.sourceType!.isNotEmpty) {
      parts.add(item.sourceType!);
    }
    if (summary != null) {
      if (summary.durationSec > 0) parts.add(formatDuration(summary.durationSec));
      if (summary.qualityLabel.isNotEmpty) parts.add(summary.qualityLabel);
      if (summary.totalBytes > 0) parts.add(formatBytes(summary.totalBytes));
    } else if (item.probing) {
      parts.add('探测中…');
    }
    return parts.isEmpty ? item.url : parts.join(' · ');
  }
}
