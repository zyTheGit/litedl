import 'package:flutter/material.dart';
import 'package:litedl/core/models/browser_history_entry.dart';
import 'package:litedl/features/browser/browser_bookmarks_store.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 地址栏联想条目（合并书签与浏览历史后的统一视图模型）。
@immutable
class UrlSuggestion {
  const UrlSuggestion({
    required this.url,
    required this.title,
    required this.isBookmark,
    this.timestampMs = 0,
  });

  final String url;
  final String title;
  final bool isBookmark;
  final int timestampMs;

  String get displayTitle {
    final trimmed = title.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final host = Uri.tryParse(url)?.host ?? '';
    return host.isEmpty ? url : host;
  }
}

/// 根据输入词从书签与浏览历史生成去重、排序后的地址联想列表。
List<UrlSuggestion> buildUrlSuggestions({
  required String query,
  required List<BrowserBookmark> bookmarks,
  required List<BrowserHistoryEntry> history,
  int limit = 6,
}) {
  if (limit <= 0) return const [];

  final merged = <String, UrlSuggestion>{};
  for (final bm in bookmarks) {
    final url = bm.url.trim();
    if (url.isEmpty) continue;
    merged.putIfAbsent(
      url,
      () => UrlSuggestion(
        url: url,
        title: bm.title.trim(),
        isBookmark: true,
        timestampMs: bm.createdAtMs,
      ),
    );
  }

  for (final entry in history) {
    final url = entry.url.trim();
    if (url.isEmpty) continue;
    final existing = merged[url];
    if (existing == null) {
      merged[url] = UrlSuggestion(
        url: url,
        title: entry.title.trim(),
        isBookmark: false,
        timestampMs: entry.visitedAt,
      );
    } else if (existing.title.isEmpty && entry.title.trim().isNotEmpty) {
      merged[url] = UrlSuggestion(
        url: existing.url,
        title: entry.title.trim(),
        isBookmark: existing.isBookmark,
        timestampMs: existing.timestampMs,
      );
    }
  }

  final q = query.trim().toLowerCase();
  if (q.isEmpty) {
    final all = merged.values.toList()
      ..sort((a, b) {
        if (a.isBookmark != b.isBookmark) return a.isBookmark ? -1 : 1;
        return b.timestampMs.compareTo(a.timestampMs);
      });
    return all.take(limit).toList(growable: false);
  }

  final scored = <_ScoredSuggestion>[];
  for (final item in merged.values) {
    final score = _scoreSuggestion(item, q);
    if (score > 0) {
      scored.add(_ScoredSuggestion(item: item, score: score));
    }
  }

  scored.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    if (a.item.isBookmark != b.item.isBookmark) {
      return a.item.isBookmark ? -1 : 1;
    }
    return b.item.timestampMs.compareTo(a.item.timestampMs);
  });

  return scored.take(limit).map((e) => e.item).toList(growable: false);
}

int _scoreSuggestion(UrlSuggestion item, String q) {
  final urlLower = item.url.toLowerCase();
  final titleLower = item.title.toLowerCase();
  final urlMatched = urlLower.contains(q);
  final titleMatched = titleLower.contains(q);
  if (!urlMatched && !titleMatched) return 0;

  var score = 0;
  final host = (Uri.tryParse(item.url)?.host ?? '').toLowerCase();
  final bareHost = host.startsWith('www.') ? host.substring(4) : host;

  if (host.startsWith(q) || bareHost.startsWith(q)) {
    score += 40;
  } else if (urlMatched) {
    score += 15;
  }

  if (titleLower.startsWith(q)) {
    score += 30;
  } else if (titleMatched) {
    score += 10;
  }

  if (item.isBookmark) {
    score += 30;
  }
  return score;
}

class _ScoredSuggestion {
  const _ScoredSuggestion({required this.item, required this.score});
  final UrlSuggestion item;
  final int score;
}

/// 地址栏下方的悬浮联想列表。
class BrowserUrlSuggestions extends StatelessWidget {
  const BrowserUrlSuggestions({
    super.key,
    required this.suggestions,
    required this.onSelect,
    this.maxHeight = 280,
  });

  final List<UrlSuggestion> suggestions;
  final ValueChanged<String> onSelect;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    if (suggestions.isEmpty) return const SizedBox.shrink();
    final colors = context.appColors;

    return Material(
      color: colors.bgSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.borderHairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < suggestions.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.borderHairline),
                _SuggestionRow(
                  suggestion: suggestions[i],
                  onTap: () => onSelect(suggestions[i].url),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    required this.suggestion,
    required this.onTap,
  });

  final UrlSuggestion suggestion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              AppIcon(
                suggestion.isBookmark ? AppIconKind.globe : AppIconKind.clock,
                size: 16,
                color: suggestion.isBookmark ? colors.accent : colors.textMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      suggestion.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyMedium
                          .copyWith(color: colors.textPrimary),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      suggestion.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.meta.copyWith(color: colors.textMuted),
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
}
