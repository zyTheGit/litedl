import 'package:flutter/material.dart';
import 'package:litedl/features/browser/browser_bookmarks_store.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 弹出浏览器书签底部面板，点击条目返回选中的 URL。
Future<String?> showBrowserBookmarksSheet(
  BuildContext context,
  BrowserBookmarksStore store, {
  String? currentUrl,
  String? currentTitle,
}) {
  return showModalBottomSheet<String>(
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
        child: BrowserBookmarksPanel(
          store: store,
          currentUrl: currentUrl,
          currentTitle: currentTitle,
        ),
      );
    },
  );
}

/// 书签面板主体（可独立用于单测或内嵌）。
class BrowserBookmarksPanel extends StatelessWidget {
  const BrowserBookmarksPanel({
    super.key,
    required this.store,
    this.currentUrl,
    this.currentTitle,
  });

  final BrowserBookmarksStore store;
  final String? currentUrl;
  final String? currentTitle;

  String? get _validCurrentUrl {
    final raw = currentUrl?.trim() ?? '';
    if (raw.isEmpty || raw == 'about:blank') return null;
    return BrowserBookmarksStore.normalizeUrl(raw);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final colors = context.appColors;
        final items = store.items;
        final activeUrl = _validCurrentUrl;
        final isBookmarked = activeUrl != null && store.contains(activeUrl);

        return SafeArea(
          top: false,
          child: Column(
            children: [
              _BookmarksHeader(
                count: items.length,
                canClear: items.isNotEmpty,
                onClear: store.clear,
              ),
              if (activeUrl != null) ...[
                _CurrentPageActionRow(
                  url: activeUrl,
                  title: currentTitle ?? '',
                  isBookmarked: isBookmarked,
                  onToggle: () {
                    if (isBookmarked) {
                      store.remove(activeUrl);
                    } else {
                      store.add(activeUrl, currentTitle ?? '');
                    }
                  },
                ),
                Divider(height: 1, color: colors.borderHairline),
              ],
              Expanded(
                child: items.isEmpty
                    ? const Center(child: _EmptyBookmarksView())
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        itemCount: items.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: colors.borderHairline),
                        itemBuilder: (context, index) {
                          final bookmark = items[index];
                          return _BookmarkRow(
                            bookmark: bookmark,
                            onSelect: () =>
                                Navigator.of(context).pop(bookmark.url),
                            onDelete: () => store.remove(bookmark.url),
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

class _BookmarksHeader extends StatelessWidget {
  const _BookmarksHeader({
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
              '书签 ($count)',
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

class _CurrentPageActionRow extends StatelessWidget {
  const _CurrentPageActionRow({
    required this.url,
    required this.title,
    required this.isBookmarked,
    required this.onToggle,
  });

  final String url;
  final String title;
  final bool isBookmarked;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final trimmedTitle = title.trim();
    final label = trimmedTitle.isNotEmpty
        ? trimmedTitle
        : (Uri.tryParse(url)?.host ?? url);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.meta.copyWith(color: colors.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            height: 44,
            child: TextButton(
              onPressed: onToggle,
              style: TextButton.styleFrom(
                backgroundColor:
                    isBookmarked ? colors.bgSecondary : colors.accentSoft,
                foregroundColor:
                    isBookmarked ? colors.textPrimary : colors.accent,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                isBookmarked ? '取消收藏' : '收藏当前页',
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

class _BookmarkRow extends StatelessWidget {
  const _BookmarkRow({
    required this.bookmark,
    required this.onSelect,
    required this.onDelete,
  });

  final BrowserBookmark bookmark;
  final VoidCallback onSelect;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: onSelect,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      bookmark.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyMedium
                          .copyWith(color: colors.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      bookmark.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          AppTypography.meta.copyWith(color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: '删除书签',
                onPressed: onDelete,
                icon: AppIcon(AppIconKind.trash, size: 16, color: colors.textMuted),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyBookmarksView extends StatelessWidget {
  const _EmptyBookmarksView();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(AppIconKind.globe, size: 34, color: colors.textMuted),
          const SizedBox(height: 12),
          Text(
            '还没有收藏站点，打开网页后可在此一键收藏',
            textAlign: TextAlign.center,
            style: AppTypography.meta.copyWith(color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}
