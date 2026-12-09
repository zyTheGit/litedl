import 'package:flutter/material.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/settings/search_engine_row.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 嗅探页「⋮ 更多」统一圆角底部操作面板。
Future<void> showBrowserMoreSheet(
  BuildContext context, {
  required bool canClosePage,
  required bool desktopUaEnabled,
  required int sniffCount,
  required String searchEngineLabel,
  required int bookmarkCount,
  required int historyCount,
  required VoidCallback onReload,
  required VoidCallback onClosePage,
  required VoidCallback onOpenDrawer,
  required VoidCallback onToggleUa,
  VoidCallback? onOpenSearchEngine,
  VoidCallback? onOpenBookmarks,
  required VoidCallback onOpenHistory,
  required VoidCallback onOpenDebug,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => _BrowserMoreSheet(
      canClosePage: canClosePage,
      desktopUaEnabled: desktopUaEnabled,
      sniffCount: sniffCount,
      searchEngineLabel: searchEngineLabel,
      bookmarkCount: bookmarkCount,
      historyCount: historyCount,
      onAction: (action) {
        Navigator.of(sheetCtx).pop();
        action();
      },
      onReload: onReload,
      onClosePage: onClosePage,
      onOpenDrawer: onOpenDrawer,
      onToggleUa: onToggleUa,
      onOpenSearchEngine: onOpenSearchEngine,
      onOpenBookmarks: onOpenBookmarks,
      onOpenHistory: onOpenHistory,
      onOpenDebug: onOpenDebug,
    ),
  );
}

/// 贴底紧凑型默认搜索引擎弹窗：按实际内容收缩，不被顶部状态栏遮挡。
Future<void> showSearchEngineSheet(
  BuildContext context,
  DownloadsController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) {
      final colors = sheetCtx.appColors;
      return SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            color: colors.bgSurface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            border: Border(top: BorderSide(color: colors.borderHairline)),
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _SheetDragHandle(),
                ListenableBuilder(
                  listenable: controller,
                  builder: (_, _) => SearchEngineRow(
                    config: controller.searchEngine,
                    onChanged: controller.updateSearchEngine,
                    onCommitted: () => Navigator.of(sheetCtx).pop(),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _BrowserMoreSheet extends StatelessWidget {
  const _BrowserMoreSheet({
    required this.canClosePage,
    required this.desktopUaEnabled,
    required this.sniffCount,
    required this.searchEngineLabel,
    required this.bookmarkCount,
    required this.historyCount,
    required this.onAction,
    required this.onReload,
    required this.onClosePage,
    required this.onOpenDrawer,
    required this.onToggleUa,
    required this.onOpenSearchEngine,
    required this.onOpenBookmarks,
    required this.onOpenHistory,
    required this.onOpenDebug,
  });

  final bool canClosePage;
  final bool desktopUaEnabled;
  final int sniffCount;
  final String searchEngineLabel;
  final int bookmarkCount;
  final int historyCount;
  final void Function(VoidCallback action) onAction;
  final VoidCallback onReload;
  final VoidCallback onClosePage;
  final VoidCallback onOpenDrawer;
  final VoidCallback onToggleUa;
  final VoidCallback? onOpenSearchEngine;
  final VoidCallback? onOpenBookmarks;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenDebug;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: colors.bgSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          border: Border(top: BorderSide(color: colors.borderHairline)),
        ),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _SheetDragHandle(),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _QuickActionTile(
                      icon: AppIconKind.retry,
                      label: '刷新',
                      onPressed: () => onAction(onReload),
                    ),
                    const SizedBox(width: 8),
                    _QuickActionTile(
                      buttonKey: const Key('browserSheetClosePageBtn'),
                      icon: AppIconKind.close,
                      label: '关闭页面',
                      onPressed:
                          canClosePage ? () => onAction(onClosePage) : null,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(height: 1, thickness: 1, color: colors.borderHairline),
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
        ),
      ),
    );
  }
}

class _SheetDragHandle extends StatelessWidget {
  const _SheetDragHandle();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: Center(
        child: Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: context.appColors.borderHairline,
            borderRadius: BorderRadius.circular(99),
          ),
        ),
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    this.buttonKey,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final Key? buttonKey;
  final AppIconKind icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final enabled = onPressed != null;
    final fg = enabled
        ? colors.textPrimary
        : colors.textMuted.withValues(alpha: 0.45);
    final glyph = AppIcon(icon, size: 18, color: fg);
    return Expanded(
      child: SizedBox(
        height: 44,
        child: OutlinedButton(
          key: buttonKey,
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            backgroundColor: colors.bgSecondary,
            side: BorderSide(color: colors.borderHairline),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              glyph,
              const SizedBox(width: 8),
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: AppTypography.meta.copyWith(color: fg),
              ),
            ],
          ),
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
                    style: AppTypography.body.copyWith(color: colors.textPrimary),
                  ),
                ),
                Text(
                  meta,
                  maxLines: 1,
                  softWrap: false,
                  style: AppTypography.tabular(
                    AppTypography.meta.copyWith(
                      color: accentMeta ? colors.accent : colors.textMuted,
                      fontWeight:
                          accentMeta ? FontWeight.w600 : FontWeight.w400,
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
