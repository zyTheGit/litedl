import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/browser_history_entry.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/browser/browser_bookmarks_sheet.dart';
import 'package:litedl/features/browser/browser_bookmarks_store.dart';
import 'package:litedl/features/browser/browser_url_suggestions.dart';
import 'package:litedl/features/browser/sniff_batch_sheet.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('BrowserBookmarksStore', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('支持增删去重、更新标题与上限 100 条截断', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = BrowserBookmarksStore(prefs);

      expect(await store.add('about:blank', '空白页'), isFalse);
      expect(await store.add('https://example.com/v1', '旧标题'), isTrue);
      expect(store.contains('https://example.com/v1'), isTrue);
      expect(store.length, 1);

      // 同 URL 去重并更新标题。
      expect(await store.add('https://example.com/v1', '新标题'), isTrue);
      expect(store.length, 1);
      expect(store.items.first.title, '新标题');

      // 超过 100 条上限时保留最新 100 条。
      for (var i = 0; i < 105; i++) {
        await store.add('https://site$i.example.com/', 'Site $i', createdAtMs: i);
      }
      expect(store.length, 100);
      expect(store.items.first.url, 'https://site104.example.com/');

      // 从 SharedPreferences 重建仍可读取持久化结果。
      final reloaded = BrowserBookmarksStore(prefs);
      expect(reloaded.length, 100);
      expect(reloaded.contains('https://site104.example.com/'), isTrue);

      expect(await store.remove('https://site104.example.com/'), isTrue);
      expect(store.contains('https://site104.example.com/'), isFalse);

      expect(await store.clear(), isTrue);
      expect(store.isEmpty, isTrue);
    });
  });

  group('buildUrlSuggestions & BrowserUrlSuggestions', () {
    test('按书签优先、前缀匹配排序并去重', () {
      const bookmarks = [
        BrowserBookmark(
          url: 'https://video.example.com/watch',
          title: 'Example Video',
          createdAtMs: 200,
        ),
        BrowserBookmark(
          url: 'https://news.test.org/',
          title: 'Daily News',
          createdAtMs: 100,
        ),
      ];
      const history = [
        BrowserHistoryEntry(
          url: 'https://video.example.com/watch',
          title: 'Example Video History',
          visitedAt: 500,
        ),
        BrowserHistoryEntry(
          url: 'https://docs.example.com/guide',
          title: 'Docs Guide',
          visitedAt: 400,
        ),
        BrowserHistoryEntry(
          url: 'https://example.org/home',
          title: 'Example Org',
          visitedAt: 300,
        ),
      ];

      final results = buildUrlSuggestions(
        query: 'example',
        bookmarks: bookmarks,
        history: history,
        limit: 6,
      );

      // 去重后应有 3 条匹配，news.test.org 不匹配被排除。
      expect(results.length, 3);
      // 书签且包含 example 的记录排第一，且不与历史重复。
      expect(results.first.url, 'https://video.example.com/watch');
      expect(results.first.isBookmark, isTrue);
      // host 以 example 开头的排在中间子串之前。
      expect(results[1].url, 'https://example.org/home');
      expect(results[2].url, 'https://docs.example.com/guide');

      // limit 限制生效。
      final limited = buildUrlSuggestions(
        query: 'example',
        bookmarks: bookmarks,
        history: history,
        limit: 2,
      );
      expect(limited.length, 2);
    });

    testWidgets('BrowserUrlSuggestions 点击条目触发回调', (tester) async {
      String? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(
            body: BrowserUrlSuggestions(
              suggestions: const [
                UrlSuggestion(
                  url: 'https://m.example.com/',
                  title: '示例站点',
                  isBookmark: true,
                ),
              ],
              onSelect: (url) => picked = url,
            ),
          ),
        ),
      );

      await tester.tap(find.text('示例站点'));
      expect(picked, 'https://m.example.com/');
    });
  });

  group('showBrowserBookmarksSheet', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets('支持收藏当前页、点击返回 URL 与删除书签', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final store = BrowserBookmarksStore(prefs);
      await store.add('https://saved.example.com/', '已收藏站点');

      String? returnedUrl;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    returnedUrl = await showBrowserBookmarksSheet(
                      context,
                      store,
                      currentUrl: 'https://current.example.com/',
                      currentTitle: '当前页面',
                    );
                  },
                  child: const Text('打开书签'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开书签'));
      await tester.pumpAndSettle();

      // 顶部快捷收藏按钮可见，点击后将当前页加入书签并变为「取消收藏」。
      expect(find.text('收藏当前页'), findsOneWidget);
      await tester.tap(find.text('收藏当前页'));
      await tester.pumpAndSettle();
      expect(store.contains('https://current.example.com/'), isTrue);
      expect(find.text('取消收藏'), findsOneWidget);

      // 删除第一条书签。
      await tester.tap(find.byTooltip('删除书签').first);
      await tester.pumpAndSettle();
      expect(store.length, 1);

      // 点击剩余书签条目返回选中 URL。
      await tester.tap(find.text('已收藏站点'));
      await tester.pumpAndSettle();
      expect(returnedUrl, 'https://saved.example.com/');
    });
  });

  group('showSniffBatchImportSheet', () {
    List<SniffItem> buildItems() => const [
          SniffItem(
            id: 's1',
            url: 'https://cdn.example.com/video_1080p.m3u8',
            pageTitle: 'https://example.com/p1',
            headers: {},
            probing: false,
            capturedAt: 1000,
            sourceType: 'M3U8',
          ),
          SniffItem(
            id: 's2',
            url: 'https://cdn.example.com/video_720p.mp4',
            pageTitle: 'https://example.com/p2',
            headers: {},
            probing: false,
            capturedAt: 2000,
            sourceType: 'MP4',
          ),
        ];

    testWidgets('支持全选/反选、格式切换与提交回调', (tester) async {
      List<SniffItem>? submittedItems;
      TargetFormat? submittedFormat;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showSniffBatchImportSheet(
                    context,
                    items: buildItems(),
                    defaultFormat: TargetFormat.mp4,
                    onConfirm: (selected, format) async {
                      submittedItems = selected;
                      submittedFormat = format;
                    },
                  ),
                  child: const Text('批量导入弹窗'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('批量导入弹窗'));
      await tester.pumpAndSettle();

      // 默认全选 2 条。
      expect(find.text('批量下载 (2)'), findsOneWidget);
      expect(find.text('取消全选'), findsOneWidget);

      // 取消全选后按钮不可用。
      await tester.tap(find.text('取消全选'));
      await tester.pumpAndSettle();
      expect(find.text('批量下载 (0)'), findsOneWidget);
      expect(find.text('全选'), findsOneWidget);

      // 单选第一条，再点反选变成仅第二条。
      await tester.tap(find.text('video_1080p.m3u8'));
      await tester.pumpAndSettle();
      expect(find.text('批量下载 (1)'), findsOneWidget);

      await tester.tap(find.text('反选'));
      await tester.pumpAndSettle();
      expect(find.text('批量下载 (1)'), findsOneWidget);

      // 再点全选恢复 2 条，并切换输出格式为 MKV。
      await tester.tap(find.text('全选'));
      await tester.pumpAndSettle();
      expect(find.text('批量下载 (2)'), findsOneWidget);

      await tester.tap(find.text('MKV'));
      await tester.pumpAndSettle();

      // 提交回调。
      await tester.tap(find.text('批量下载 (2)'));
      await tester.pumpAndSettle();

      expect(submittedItems?.map((e) => e.id).toList(), ['s1', 's2']);
      expect(submittedFormat, TargetFormat.mkv);
    });
  });
}
