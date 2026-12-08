import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/browser_history_entry.dart';
import 'package:litedl/core/storage/browser_history_log.dart';

void main() {
  group('BrowserHistoryLog', () {
    test('新访问插到最前，只收 http/https', () {
      final log = BrowserHistoryLog();
      log.record('https://a.com/1');
      log.record('about:blank');
      log.record('file:///sdcard/x.html');
      log.record('http://b.com/2');

      expect(log.entries.map((e) => e.url), [
        'http://b.com/2',
        'https://a.com/1',
      ]);
    });

    test('同一 URL 再访问只保留一条并置顶', () {
      final log = BrowserHistoryLog();
      log.record('https://a.com', visitedAt: 1000);
      log.record('https://b.com', visitedAt: 2000);
      final changed = log.record('https://a.com', visitedAt: 3000);

      expect(changed, isTrue);
      expect(log.length, 2);
      expect(log.entries.first.url, 'https://a.com');
      expect(log.entries.first.visitedAt, 3000);
    });

    test('已在最前且标题未变时只更新时间，不触发写盘', () {
      var writes = 0;
      final log = BrowserHistoryLog(
        initial: const [
          BrowserHistoryEntry(url: 'https://a.com', title: 'A', visitedAt: 1000),
        ],
        onChanged: (_) => writes++,
      );

      final changed = log.record('https://a.com', visitedAt: 2000);

      expect(changed, isFalse);
      expect(writes, 0);
      expect(log.entries.first.visitedAt, 2000);
    });

    test('超过上限截断最旧记录', () {
      final log = BrowserHistoryLog(maxEntries: 3);
      for (var i = 0; i < 5; i++) {
        log.record('https://site.com/$i');
      }
      expect(log.length, 3);
      expect(log.entries.first.url, 'https://site.com/4');
      expect(log.entries.last.url, 'https://site.com/2');
    });

    test('标题回填只改对应条目，空标题忽略', () {
      final log = BrowserHistoryLog();
      log.record('https://a.com');
      expect(log.updateTitle('https://a.com', '  '), isFalse);
      expect(log.updateTitle('https://unknown.com', 'X'), isFalse);
      expect(log.updateTitle('https://a.com', '页面标题'), isTrue);
      expect(log.entries.first.displayTitle, '页面标题');
      expect(log.entries.first.title, '页面标题');
    });

    test('删除单条与清空都返回是否发生变更', () {
      final log = BrowserHistoryLog();
      log.record('https://a.com');
      expect(log.remove('https://missing.com'), isFalse);
      expect(log.remove('https://a.com'), isTrue);
      expect(log.isEmpty, isTrue);

      expect(log.clear(), isFalse);
      log.record('https://b.com');
      expect(log.clear(), isTrue);
      expect(log.isEmpty, isTrue);
    });

    test('displayTitle 在标题为空时退回域名', () {
      const entry = BrowserHistoryEntry(
        url: 'https://m.example.com/path?x=1',
        visitedAt: 0,
      );
      expect(entry.displayTitle, 'm.example.com');
      expect(entry.hostLabel, 'm.example.com');
    });

    test('内容变化通知监听者，同页仅刷新时间不通知', () {
      var notified = 0;
      final log = BrowserHistoryLog(onChanged: (_) {});
      log.addListener(() => notified++);

      log.record('https://a.com', visitedAt: 1000);
      expect(notified, 1);

      log.record('https://a.com', visitedAt: 2000);
      expect(notified, 1);

      log.updateTitle('https://a.com', 'A 站');
      expect(notified, 2);

      log.clear();
      expect(notified, 3);
    });

    test('JSON 编解码可往返，坏数据降级为空列表', () {
      const entries = [
        BrowserHistoryEntry(
          url: 'https://a.com',
          title: 'A 站',
          visitedAt: 1700000000000,
        ),
      ];
      final decoded =
          BrowserHistoryEntry.decodeList(BrowserHistoryEntry.encodeList(entries));
      expect(decoded.length, 1);
      expect(decoded.first.url, 'https://a.com');
      expect(decoded.first.title, 'A 站');
      expect(decoded.first.visitedAt, 1700000000000);

      expect(BrowserHistoryEntry.decodeList(null), isEmpty);
      expect(BrowserHistoryEntry.decodeList('不是 JSON'), isEmpty);
      expect(BrowserHistoryEntry.decodeList('{"a":1}'), isEmpty);
      expect(BrowserHistoryEntry.decodeList('[{"title":"缺 url"}]'), isEmpty);
    });
  });
}
