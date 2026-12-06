import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/browser/sniff_capture_bridge.dart';
import 'package:litedl/features/browser/sniff_debug_page.dart';

void main() {
  group('SniffDebugLog', () {
    test('超出上限后丢弃最旧条目，保持环形容量', () {
      final log = SniffDebugLog();
      for (var i = 0; i < SniffDebugLog.maxEntries + 20; i++) {
        log.add(SniffDebugKind.system, 'msg-$i');
      }
      expect(log.length, SniffDebugLog.maxEntries);
      final entries = log.entries;
      expect(entries.first.message, 'msg-20');
      expect(entries.last.message, 'msg-${SniffDebugLog.maxEntries + 19}');
    });

    test('add 与 clear 会通知监听者', () {
      final log = SniffDebugLog();
      var notified = 0;
      log.addListener(() => notified++);

      log.add(SniffDebugKind.nativeHit, 'https://a.com/master.m3u8');
      expect(notified, 1);

      log.clear();
      expect(notified, 2);
      expect(log.length, 0);

      // 已是空列表时 clear 不再通知。
      log.clear();
      expect(notified, 2);
    });

    test('空 detail 归一为 null', () {
      final log = SniffDebugLog()..add(SniffDebugKind.console, 'hello', '');
      expect(log.entries.single.detail, isNull);
    });

    test('clock 输出 HH:mm:ss', () {
      final entry = SniffDebugEntry(
        kind: SniffDebugKind.system,
        message: 'x',
        at: DateTime(2026, 1, 2, 3, 4, 5),
      );
      expect(entry.clock, '03:04:05');
    });
  });

  group('SniffCaptureBridge 静态判定', () {
    test('shortenUrl 保留短 URL 原样', () {
      const url = 'https://a.com/master.m3u8';
      expect(SniffCaptureBridge.shortenUrl(url), url);
    });

    test('shortenUrl 折叠超长 URL 为主机 + 路径尾部', () {
      final long = 'https://cdn.example.com/${'a' * 120}/video.m3u8?token=${'b' * 80}';
      final short = SniffCaptureBridge.shortenUrl(long);
      expect(short.length, lessThan(long.length));
      expect(short.startsWith('cdn.example.com'), isTrue);
      expect(short.endsWith('video.m3u8'), isTrue);
    });

    test('looksMediaLike 只认媒体特征，不误判普通子资源', () {
      expect(
        SniffCaptureBridge.looksMediaLike('https://a.com/x.m3u8?t=1', null),
        isTrue,
      );
      expect(
        SniffCaptureBridge.looksMediaLike('https://a.com/frag.m4s', null),
        isTrue,
      );
      expect(
        SniffCaptureBridge.looksMediaLike('https://a.com/play', 'application/x-mpegurl'),
        isTrue,
      );
      expect(
        SniffCaptureBridge.looksMediaLike('https://a.com/app.js', 'text/javascript'),
        isFalse,
      );
      expect(
        SniffCaptureBridge.looksMediaLike('https://a.com/logo.png', 'image/png'),
        isFalse,
      );
    });
  });
}
