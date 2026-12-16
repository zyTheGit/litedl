import 'package:flutter/material.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/settings/search_engine_row.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_bottom_sheet.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 嗅探页「⋮ 更多」统一圆角底部操作面板。
Future<void> showBrowserMoreSheet(
  BuildContext context, {
  required bool desktopUaEnabled,
  required int sniffCount,
  required String searchEngineLabel,
  required int bookmarkCount,
  required int historyCount,
  required VoidCallback onOpenDrawer,
  required VoidCallback onToggleUa,
  VoidCallback? onOpenSearchEngine,
  VoidCallback? onOpenBookmarks,
  required VoidCallback onOpenHistory,
  required VoidCallback onOpenDebug,
}) {
  return showAppBottomSheet<void>(
    context: context,
    builder: (sheetCtx) => _BrowserMoreSheet(
      desktopUaEnabled: desktopUaEnabled,
      sniffCount: sniffCount,
      searchEngineLabel: searchEngineLabel,
      bookmarkCount: bookmarkCount,
      historyCount: historyCount,
      onAction: (action) {
        Navigator.of(sheetCtx).pop();
        action();
      },
      onOpenDrawer: onOpenDrawer,
      onToggleUa: onToggleUa,
      onOpenSearchEngine: onOpenSearchEngine,
      onOpenBookmarks: onOpenBookmarks,
      onOpenHistory: onOpenHistory,
      onOpenDebug: onOpenDebug,
    ),
  );
}

/// 默认搜索引擎弹窗：与浏览记录等底部弹框保持统一高度与顶部下滑方块。
Future<void> showSearchEngineSheet(
  BuildContext context,
  DownloadsController controller,
) {
  return showAppBottomSheet<void>(
    context: context,
    builder: (sheetCtx) {
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
          ),
          child: ListenableBuilder(
            listenable: controller,
            builder: (_, _) => SearchEngineRow(
              config: controller.searchEngine,
              onChanged: controller.updateSearchEngine,
              onCommitted: () => Navigator.of(sheetCtx).pop(),
            ),
          ),
        ),
      );
    },
  );
}

class _BrowserMoreSheet extends StatelessWidget {
  const _BrowserMoreSheet({
    required this.desktopUaEnabled,
    required this.sniffCount,
    required this.searchEngineLabel,
    required this.bookmarkCount,
    required this.historyCount,
    required this.onAction,
    required this.onOpenDrawer,
    required this.onToggleUa,
    required this.onOpenSearchEngine,
    required this.onOpenBookmarks,
    required this.onOpenHistory,
    required this.onOpenDebug,
  });

  final bool desktopUaEnabled;
  final int sniffCount;
  final String searchEngineLabel;
  final int bookmarkCount;
  final int historyCount;
  final void Function(VoidCallback action) onAction;
  final VoidCallback onOpenDrawer;
  final VoidCallback onToggleUa;
  final VoidCallback? onOpenSearchEngine;
  final VoidCallback? onOpenBookmarks;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenDebug;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MoreMenuRow(
              icon: AppIconKind.download,
              label: '嗅探结果',
              meta: '$sniffCount 条',
              accentMeta: sniffCount > 0,
              onTap: () => onAction(onOpenDrawer),
            ),
            _MoreMenuRow(
              icon: AppIconKind.globe,
              label: '网页模式',
              meta: desktopUaEnabled ? '桌面版' : '手机版',
              onTap: () => onAction(onToggleUa),
            ),
            if (onOpenSearchEngine != null)
              _MoreMenuRow(
                icon: AppIconKind.globe,
                label: '默认搜索引擎',
                meta: searchEngineLabel,
                onTap: () => onAction(onOpenSearchEngine!),
              ),
            if (onOpenBookmarks != null)
              _MoreMenuRow(
                icon: AppIconKind.bookmark,
                label: '书签收藏',
                meta: '$bookmarkCount 个',
                onTap: () => onAction(onOpenBookmarks!),
              ),
            _MoreMenuRow(
              icon: AppIconKind.clock,
              label: '浏览记录',
              meta: '$historyCount 条',
              onTap: () => onAction(onOpenHistory),
            ),
            _MoreMenuRow(
              icon: AppIconKind.more,
              label: '调试诊断',
              meta: '查看流水',
              showDivider: false,
              onTap: () => onAction(onOpenDebug),
            ),
          ],
        ),
      ),
    );
  }
}

class _MoreMenuRow extends StatelessWidget {
  const _MoreMenuRow({
    required this.icon,
    required this.label,
    required this.meta,
    required this.onTap,
    this.accentMeta = false,
    this.showDivider = true,
  });

  final AppIconKind icon;
  final String label;
  final String meta;
  final VoidCallback onTap;
  final bool accentMeta;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                AppIcon(icon, size: 18, color: colors.textPrimary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                Text(
                  meta,
                  maxLines: 1,
                  softWrap: false,
                  style: AppTypography.tabular(
                    AppTypography.meta.copyWith(
                      color: accentMeta ? colors.accent : colors.textMuted,
                      fontWeight: accentMeta
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (showDivider)
          Divider(height: 1, thickness: 1, color: colors.borderHairline),
      ],
    );
  }
}
