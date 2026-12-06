import 'package:flutter/material.dart';
import 'package:litedl/core/models/browser_history_entry.dart';
import 'package:litedl/core/storage/browser_history_log.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 浏览记录面板：最新在上，支持单条删除、整体清空、点击回访。
///
/// 与嗅探结果抽屉分开放：抽屉是"本次会话捕获到的资源"，历史是"长期访问过的页面"，
/// 混在一个列表里会让两个语义互相污染。
class BrowserHistoryPanel extends StatefulWidget {
  const BrowserHistoryPanel({
    super.key,
    required this.history,
    required this.onOpen,
  });

  final BrowserHistoryLog history;
  final ValueChanged<String> onOpen;

  @override
  State<BrowserHistoryPanel> createState() => _BrowserHistoryPanelState();
}

class _BrowserHistoryPanelState extends State<BrowserHistoryPanel> {
  void _remove(String url) {
    if (!widget.history.remove(url)) return;
    setState(() {});
  }

  void _clearAll() {
    if (!widget.history.clear()) return;
    setState(() {});
  }

  void _open(String url) {
    Navigator.of(context).maybePop();
    widget.onOpen(url);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final entries = widget.history.entries;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _HeaderRow(
            count: entries.length,
            canClear: entries.isNotEmpty,
            onClear: _clearAll,
          ),
          Expanded(
            child: entries.isEmpty
                ? const _EmptyHistoryView()
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: colors.borderHairline),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return _HistoryRow(
                        entry: entry,
                        onOpen: () => _open(entry.url),
                        onDelete: () => _remove(entry.url),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// 弹出浏览记录（底部上滑），点击条目回调 [onOpen]。
Future<void> showBrowserHistorySheet(
  BuildContext context, {
  required BrowserHistoryLog history,
  required ValueChanged<String> onOpen,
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
        child: BrowserHistoryPanel(history: history, onOpen: onOpen),
      );
    },
  );
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.count,
    required this.canClear,
    required this.onClear,
  });

  final int count;
  final bool canClear;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '浏览记录 ($count)',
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

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.entry,
    required this.onOpen,
    required this.onDelete,
  });

  final BrowserHistoryEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final host = entry.hostLabel;
    final time = formatRelativeTime(entry.visitedAt);
    final subtitle = host.isEmpty ? time : '$host · $time';
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodyMedium
                        .copyWith(color: colors.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.meta.copyWith(color: colors.textMuted),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '删除该记录',
              onPressed: onDelete,
              icon: AppIcon(AppIconKind.trash, size: 16, color: colors.textMuted),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyHistoryView extends StatelessWidget {
  const _EmptyHistoryView();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(AppIconKind.clock, size: 34, color: colors.textMuted),
          const SizedBox(height: 12),
          Text(
            '还没有浏览记录，用地址栏打开网页后就会出现在这里',
            textAlign: TextAlign.center,
            style: AppTypography.meta.copyWith(color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}
