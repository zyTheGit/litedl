import 'package:flutter/material.dart';
import 'package:litedl/features/browser/browser_constants.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_bottom_sheet.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 标签页总览条目快照：由页面按当前标签运行时生成，标题/地址随加载状态刷新。
class BrowserTabInfo {
  const BrowserTabInfo({
    required this.id,
    required this.title,
    required this.url,
    required this.isActive,
  });

  final String id;
  final String title;
  final String url;
  final bool isActive;

  bool get isBlank => url.isEmpty || url == kBrowserBlankUrl;
}

/// 嗅探页多标签总览底部面板：查看/切换/关闭已有标签页并新建标签页。
Future<void> showBrowserTabsSheet(
  BuildContext context, {
  required Listenable tabsListenable,
  required List<BrowserTabInfo> Function() tabsProvider,
  required ValueChanged<String> onSelect,
  required ValueChanged<String> onClose,
  required VoidCallback onNewTab,
}) {
  return showAppBottomSheet<void>(
    context: context,
    builder: (sheetCtx) => _BrowserTabsSheet(
      tabsListenable: tabsListenable,
      tabsProvider: tabsProvider,
      onSelect: (id) {
        Navigator.of(sheetCtx).pop();
        onSelect(id);
      },
      onClose: onClose,
      onNewTab: () {
        Navigator.of(sheetCtx).pop();
        onNewTab();
      },
    ),
  );
}

class _BrowserTabsSheet extends StatelessWidget {
  const _BrowserTabsSheet({
    required this.tabsListenable,
    required this.tabsProvider,
    required this.onSelect,
    required this.onClose,
    required this.onNewTab,
  });

  final Listenable tabsListenable;
  final List<BrowserTabInfo> Function() tabsProvider;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onClose;
  final VoidCallback onNewTab;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SafeArea(
      top: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
            child: ListenableBuilder(
              listenable: tabsListenable,
              builder: (_, _) {
                final count =
                    tabsProvider().where((tab) => !tab.isBlank).length;
                return Row(
                  children: [
                    Expanded(
                      child: Text(
                        '标签页',
                        maxLines: 1,
                        softWrap: false,
                        style: AppTypography.title.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (count > 0)
                      Text(
                        '$count',
                        style: AppTypography.tabular(
                          AppTypography.metaMedium.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    IconButton(
                      key: const Key('tabsSheetCloseBtn'),
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: AppIcon(
                        AppIconKind.close,
                        size: 20,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          Divider(height: 1, thickness: 1, color: colors.borderHairline),
          Expanded(
            child: ListenableBuilder(
              listenable: tabsListenable,
              builder: (_, _) {
                final tabs = tabsProvider()
                    .where((tab) => !tab.isBlank)
                    .toList(growable: false);
                if (tabs.isEmpty) return const _TabsEmptyPlaceholder();
                return ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (var i = 0; i < tabs.length; i++) ...[
                      _TabRow(
                        tab: tabs[i],
                        onSelect: () => onSelect(tabs[i].id),
                        onClose: () => onClose(tabs[i].id),
                      ),
                      if (i != tabs.length - 1)
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: colors.borderHairline,
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
          Divider(height: 1, thickness: 1, color: colors.borderHairline),
          Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              height: 44,
              child: OutlinedButton(
                key: const Key('newBrowserTabBtn'),
                onPressed: onNewTab,
                style: OutlinedButton.styleFrom(
                  backgroundColor: colors.bgSecondary,
                  side: BorderSide(color: colors.borderHairline),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AppIcon(
                      AppIconKind.plus,
                      size: 18,
                      color: colors.textPrimary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '新建标签页',
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.bodyMedium.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabsEmptyPlaceholder extends StatelessWidget {
  const _TabsEmptyPlaceholder();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Center(
      key: const Key('browserTabsEmptyPlaceholder'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(AppIconKind.globe, size: 42, color: colors.textMuted),
            const SizedBox(height: 14),
            Text(
              '暂无标签页',
              style: AppTypography.bodyMedium.copyWith(
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '点击下方按钮新建标签页',
              textAlign: TextAlign.center,
              style: AppTypography.meta.copyWith(color: colors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabRow extends StatelessWidget {
  const _TabRow({
    required this.tab,
    required this.onSelect,
    required this.onClose,
  });

  final BrowserTabInfo tab;
  final VoidCallback onSelect;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      key: ValueKey('browserTabRow_${tab.id}'),
      onTap: onSelect,
      child: SizedBox(
        height: 60,
        child: Row(
          children: [
            Container(
              width: 3,
              height: 32,
              decoration: BoxDecoration(
                color: tab.isActive ? colors.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tab.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body.copyWith(
                      color: tab.isActive ? colors.accent : colors.textPrimary,
                      fontWeight: tab.isActive
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tab.url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.meta.copyWith(color: colors.textMuted),
                  ),
                ],
              ),
            ),
            IconButton(
              key: ValueKey('browserTabClose_${tab.id}'),
              tooltip: '关闭标签页',
              onPressed: onClose,
              icon: AppIcon(
                AppIconKind.close,
                size: 18,
                color: colors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
