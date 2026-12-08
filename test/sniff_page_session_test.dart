import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/core/storage/browser_history_log.dart';
import 'package:litedl/features/browser/sniff_capture_bridge.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/features/browser/sniff_debug_page.dart';
import 'package:litedl/features/browser/sniff_page_session.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubGateway implements DownloadEngineGateway {
  @override
  Future<SniffSummary> probeSniffSummary(
    String url, {
    Map<String, String> headers = const {},
  }) async =>
      SniffSummary(
        sourceUrl: url,
        sourceType: SourceType.m3u8,
        isLive: false,
        isDrm: false,
        durationSec: 60,
        totalBytes: 1024,
        supportsRange: true,
        qualityLabel: '1080p',
        codecLabel: 'H.264',
        multiVariant: false,
        isEncrypted: false,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('stub gateway');
}

typedef _Fixture = ({
  SniffController sniff,
  SniffPageSession session,
  BrowserHistoryLog history,
  SniffCaptureBridge bridge,
});

Future<_Fixture> _make() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppSettingsStore.create();
  final gateway = _StubGateway();
  final downloads = DownloadsController(gateway: gateway, settingsStore: store);
  final sniff = SniffController(gateway: gateway, downloads: downloads);
  return (
    sniff: sniff,
    session: SniffPageSession(sniff: sniff, history: downloads.browserHistory),
    history: downloads.browserHistory,
    bridge: SniffCaptureBridge(sniff: sniff, log: SniffDebugLog()),
  );
}

void main() {
  group('SniffPageSession', () {
    test('主文档开始加载清空旧候选并记录访问', () async {
      final f = await _make();
      f.session.onMainFrameStarted('https://site.com/old');
      f.bridge.recordJs(
        url: 'https://cdn.com/old.m3u8',
        pageTitle: 'https://site.com/old',
      );
      await Future<void>.delayed(Duration.zero);
      expect(f.sniff.visibleItems, isNotEmpty);

      f.session.onMainFrameStarted('https://site.com/new');
      expect(f.sniff.visibleItems, isEmpty);
      expect(f.history.entries.first.url, 'https://site.com/new');
      expect(f.session.pageTitle, isEmpty);
    });

    test('标题晚到后回填历史与同页已捕获条目', () async {
      final f = await _make();
      f.session.onMainFrameStarted('https://site.com/watch');
      f.bridge.recordJs(
        url: 'https://cdn.com/a.m3u8',
        pageTitle: 'https://site.com/watch',
      );
      await Future<void>.delayed(Duration.zero);
      expect(f.sniff.visibleItems.single.pageName, isEmpty);

      f.session.onTitleResolved('https://site.com/watch', '  热门视频  ');

      expect(f.session.pageTitle, '热门视频');
      expect(f.sniff.visibleItems.single.pageName, '热门视频');
      expect(f.history.entries.single.title, '热门视频');
    });

    test('页面内跳转只记录历史，不清空已捕获结果', () async {
      final f = await _make();
      f.session.onMainFrameStarted('https://site.com/list');
      f.bridge.recordJs(
        url: 'https://cdn.com/a.m3u8',
        pageTitle: 'https://site.com/list',
      );
      await Future<void>.delayed(Duration.zero);

      f.session.onInPageVisit('https://site.com/list/2');

      expect(f.sniff.visibleItems, isNotEmpty);
      expect(f.history.entries.first.url, 'https://site.com/list/2');
    });

    test('主框架直链先于 onLoadStart 被捕获时保留并重新探测', () async {
      final f = await _make();
      // WebView 拦截回调早于 onLoadStart 的时序：条目先到，清空后不能误删。
      f.bridge.recordJs(
        url: 'https://cdn.com/live.m3u8',
        pageTitle: 'https://cdn.com/live.m3u8',
      );
      await Future<void>.delayed(Duration.zero);
      expect(f.sniff.visibleItems, hasLength(1));

      f.session.onMainFrameStarted('https://cdn.com/live.m3u8');

      expect(f.sniff.visibleItems, hasLength(1));
      await Future<void>.delayed(Duration.zero);
      expect(f.sniff.visibleItems.single.probing, isFalse);
      expect(f.sniff.visibleItems.single.probeError, isNull);
    });

    test('关闭页面清空候选与标题缓存', () async {
      final f = await _make();
      f.session.onMainFrameStarted('https://site.com/watch');
      f.session.onTitleResolved('https://site.com/watch', '页面');
      f.bridge.recordJs(
        url: 'https://cdn.com/a.m3u8',
        pageTitle: 'https://site.com/watch',
      );
      await Future<void>.delayed(Duration.zero);
      expect(f.sniff.visibleItems, isNotEmpty);

      f.session.onPageClosed();

      expect(f.sniff.visibleItems, isEmpty);
      expect(f.session.pageTitle, isEmpty);
    });
  });
}
