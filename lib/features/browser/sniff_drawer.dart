import 'package:flutter/material.dart';
import 'package:litedl/features/browser/preview_modal.dart';
import 'package:litedl/features/browser/sniff_batch_sheet.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/features/browser/sniff_item_row.dart';
import 'package:litedl/features/browser/sniff_rule_dialog.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/downloads/task_sheet.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';
import 'package:litedl/shared/widgets/app_toggle.dart';

/// 嗅探结果上滑抽屉面板（可内嵌于任何宿主）。
///
/// - 顶栏：标题 + 捕获计数、「清空」（空置灰）+ 关闭；
/// - 实时搜索栏；黑白名单过滤开关（状态联动 [DownloadsController] 的规则存储）+
///   快速新增关键字；
/// - 第一层元信息列表（[SniffItemRow]）：来源名/文件名 + 摘要 + 预览/下载按钮。
class SniffDrawerPanel extends StatefulWidget {
  const SniffDrawerPanel({
    super.key,
    required this.sniff,
    required this.downloads,
  });

  final SniffController sniff;
  final DownloadsController downloads;

  @override
  State<SniffDrawerPanel> createState() => _SniffDrawerPanelState();
}

class _SniffDrawerPanelState extends State<SniffDrawerPanel> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _addRule({required bool isBlacklist}) {
    return showAddRuleDialog(
      context,
      isBlacklist: isBlacklist,
      downloads: widget.downloads,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.sniff, widget.downloads.filterRulesListenable]),
      builder: (context, _) {
        final colors = context.appColors;
        final filtered = widget.sniff.filterResult;
        final visible = filtered.visible;
        final filteredCount = filtered.filteredCount;
        final emptyWhitelistActive = widget.sniff.whitelistEnabled &&
            !widget.downloads.whitelist.any((r) => r.enabled);
        return SafeArea(
          top: false,
          child: Column(
            children: [
              _HeaderRow(
                count: visible.length,
                canClear: visible.isNotEmpty,
                canBatch: visible.length >= 2,
                onClear: widget.sniff.clearAll,
                onBatch: () => showSniffBatchImportSheet(
                  context,
                  items: visible,
                  defaultFormat: widget.downloads.config.defaultFormat,
                  onConfirm: (selected, fmt) async {
                    final n = await widget.downloads.importBatchUrls(
                      selected.map((e) => e.url).toList(),
                      fmt,
                      headers: selected.first.headers,
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已批量加入 $n 个下载任务')),
                      );
                    }
                  },
                ),
              ),
              _SearchField(
                controller: _searchController,
                onChanged: widget.sniff.setSearch,
              ),
              _FilterControls(
                sniff: widget.sniff,
                onAddBlacklist: () => _addRule(isBlacklist: true),
                onAddWhitelist: () => _addRule(isBlacklist: false),
              ),
              if (emptyWhitelistActive)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '已开启白名单但暂无启用关键字，点右侧 + 添加后生效',
                      style: AppTypography.meta.copyWith(color: colors.textMuted),
                    ),
                  ),
                ),
              if (filteredCount + filtered.invalidCount > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '已过滤 ${filteredCount + filtered.invalidCount} 条',
                      style: AppTypography.meta.copyWith(color: colors.textMuted),
                    ),
                  ),
                ),
              Expanded(
                child: visible.isEmpty
                    ? const Center(child: SingleChildScrollView(child: _EmptySniffView()))
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        itemCount: visible.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: colors.borderHairline),
                        itemBuilder: (context, index) {
                          final item = visible[index];
                          return SniffItemRow(
                            item: item,
                            onPreview: () => showSniffPreviewSheet(
                              context,
                              controller: widget.downloads,
                              item: item,
                            ),
                            onDownload: () => showCreateTaskSheet(
                              context,
                              widget.downloads,
                              initialUrl: item.url,
                              initialHeaders: item.headers,
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 弹出嗅探抽屉（底部上滑）。
Future<void> showSniffDrawer(
  BuildContext context, {
  required SniffController sniff,
  required DownloadsController downloads,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: context.appColors.scrim,
    builder: (sheetCtx) {
      final maxHeight = MediaQuery.sizeOf(sheetCtx).height * 0.86;
      return Container(
        height: maxHeight,
        decoration: BoxDecoration(
          color: sheetCtx.appColors.bgSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          border: Border(
            top: BorderSide(color: sheetCtx.appColors.borderHairline),
          ),
        ),
        child: RepaintBoundary(
          child: SniffDrawerPanel(sniff: sniff, downloads: downloads),
        ),
      );
    },
  );
}

// ---------------------------------------------------------------- 子组件

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.count,
    required this.canClear,
    this.canBatch = false,
    required this.onClear,
    this.onBatch,
  });

  final int count;
  final bool canClear;
  final bool canBatch;
  final VoidCallback onClear;
  final VoidCallback? onBatch;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '嗅探结果 ($count)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              style: AppTypography.title.copyWith(color: colors.textPrimary),
            ),
          ),
          const SizedBox(width: 8),
          if (canBatch && onBatch != null)
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: onBatch,
                style: TextButton.styleFrom(
                  foregroundColor: colors.accent,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: const Text('批量', maxLines: 1, softWrap: false),
              ),
            ),
          SizedBox(
            height: 44,
            child: TextButton(
              onPressed: canClear ? onClear : null,
              style: TextButton.styleFrom(
                foregroundColor: colors.textPrimary,
                disabledForegroundColor:
                    colors.textMuted.withValues(alpha: 0.4),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              child: const Text('清空', maxLines: 1, softWrap: false),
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
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        maxLines: 1,
        style: AppTypography.body.copyWith(color: colors.textPrimary),
        decoration: InputDecoration(
          hintText: '搜索 URL / 文件名',
          hintStyle: AppTypography.body.copyWith(color: colors.textMuted),
          prefixIcon: Padding(
            padding: const EdgeInsets.all(14),
            child: AppIcon(AppIconKind.globe, size: 18, color: colors.textMuted),
          ),
          prefixIconConstraints:
              const BoxConstraints(minWidth: 44, minHeight: 44),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          filled: true,
          fillColor: colors.bgSecondary,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: colors.accent),
          ),
        ),
      ),
    );
  }
}

class _FilterControls extends StatelessWidget {
  const _FilterControls({
    required this.sniff,
    required this.onAddBlacklist,
    required this.onAddWhitelist,
  });

  final SniffController sniff;
  final VoidCallback onAddBlacklist;
  final VoidCallback onAddWhitelist;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: _SwitchChip(
              label: '排除黑名单',
              value: sniff.blacklistEnabled,
              onChanged: sniff.setBlacklistEnabled,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _SwitchChip(
              label: '仅看白名单',
              value: sniff.whitelistEnabled,
              onChanged: sniff.setWhitelistEnabled,
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: '新增排除关键字',
            onPressed: onAddBlacklist,
            icon: const AppIcon(AppIconKind.ban, size: 18),
            color: colors.textMuted,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: '新增包含关键字',
            onPressed: onAddWhitelist,
            icon: const AppIcon(AppIconKind.plus, size: 18),
            color: colors.textMuted,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          ),
        ],
      ),
    );
  }
}

class _SwitchChip extends StatelessWidget {
  const _SwitchChip({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style:
                    AppTypography.metaMedium.copyWith(color: colors.textPrimary),
              ),
            ),
            const SizedBox(width: 2),
            AppToggle(
              value: value,
              onChanged: onChanged,
              semanticLabel: label,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptySniffView extends StatelessWidget {
  const _EmptySniffView();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(AppIconKind.globe, size: 34, color: colors.textMuted),
          const SizedBox(height: 12),
          Text(
            '暂无已嗅探资源，刷新网页或播放视频将重新捕获',
            textAlign: TextAlign.center,
            style: AppTypography.meta.copyWith(color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}