import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/models/proxy_config.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/features/browser/sniff_drawer.dart';
import 'package:litedl/features/browser/sniff_filter_pipeline.dart';
import 'package:litedl/features/browser/sniff_item_row.dart';
import 'package:litedl/features/browser/sniff_js_hook.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeGateway implements DownloadEngineGateway {
  _FakeGateway({this.delayProbe = Duration.zero, this.throwOnProbe = false});

  final Duration delayProbe;
  final bool throwOnProbe;
  final StreamController<List<DownloadTask>> _controller =
      StreamController<List<DownloadTask>>.broadcast();
  int activeProbes = 0;
  int maxActiveProbes = 0;
  int probeCount = 0;
  final Map<String, SniffSummary> summaries = {};

  void seedSummary(String url,
      {double duration = 0, int bytes = 0, bool live = false}) {
    summaries[url] = SniffSummary(
      sourceUrl: url,
      sourceType: SourceType.m3u8,
      isLive: live,
      isDrm: false,
      durationSec: duration,
      totalBytes: bytes,
      supportsRange: true,
      qualityLabel: '1080p',
      codecLabel: 'H.265',
      multiVariant: false,
      isEncrypted: false,
    );
  }

  @override
  Stream<List<DownloadTask>> get taskUpdates => _controller.stream;

  @override
  Future<SniffSummary> probeSniffSummary(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    activeProbes++;
    if (activeProbes > maxActiveProbes) maxActiveProbes = activeProbes;
    probeCount++;
    try {
      if (delayProbe > Duration.zero) await Future<void>.delayed(delayProbe);
      if (throwOnProbe) throw Exception('probe failed');
      final summary = summaries[url];
      if (summary != null) return summary;
      return const SniffSummary(
        sourceUrl: 'x',
        sourceType: SourceType.m3u8,
        isLive: false,
        isDrm: false,
        durationSec: 0,
        totalBytes: 0,
        supportsRange: true,
        qualityLabel: '',
        codecLabel: 'UNKNOWN',
        multiVariant: false,
        isEncrypted: false,
      );
    } finally {
      activeProbes--;
    }
  }

  @override
  Future<ProbeResult> probeUrl(
    String url, {
    Map<String, String> headers = const {},
  }) async =>
      throw UnimplementedError();

  @override
  Future<DownloadTask> createTask({
    required String sourceUrl,
    required String selectedVariantUrl,
    required String name,
    required TargetFormat targetFormat,
    Map<String, String> headers = const {},
    String? selectedAudioUrl,
  }) async =>
      throw UnimplementedError();

  @override
  Future<void> pauseTask(String id) async {}
  @override
  Future<void> resumeTask(String id) async {}
  @override
  Future<void> retryTask(String id) async {}
  @override
  Future<void> prioritizeTask(String id) async {}
  @override
  Future<void> reorderTasks(List<String> orderedIds) async {}
  @override
  Future<void> deleteTask(String id, {bool deleteLocalFile = false}) async {}
  @override
  Future<void> renameTask(String id, String newName) async {}
  @override
  Future<void> switchQuality(
    String id,
    String variantUrl, {
    String? selectedAudioUrl,
  }) async {}
  @override
  Future<List<DownloadTask>> listTasks() async => const [];
  @override
  Future<void> updateConfig(EngineConfig config, {ProxyConfig? proxy}) async {}
  @override
  Future<SystemStatus> checkPermissionsAndBattery() async =>
      const SystemStatus(
          notificationsGranted: true,
          batteryOptimizationIgnored: false,
          isWifiConnected: true);
  @override
  Future<void> openBatteryOptimizationSettings() async {}
  @override
  Future<void> openExternalPlayer(String outputPath) async {}
  @override
  Future<void> shareFile(String outputPath) async {}

  @override
  Future<String?> pickSaveDirectory() async => null;

  @override
  Future<bool> hasSaveDirAccess(String saveDirUri) async => true;

  @override
  Future<Set<String>> findMissingFiles(List<String> outputPaths) async =>
      const <String>{};

  @override
  Future<int> getBrowserCacheBytes() async => 0;

  @override
  Future<String> getAppLockCapability() async => 'NONE';

  @override
  Future<bool> authenticateAppLock() async => false;

  @override
  Future<void> setSecureScreen(bool enabled) async {}

  @override
  Future<void> pauseAllTasks() async {}

  @override
  Future<void> resumeAllTasks() async {}

  @override
  Future<int> getAvailableStorageBytes() async => 0;
}

SniffItem item(String url, {String title = '', bool probing = false}) =>
    SniffItem(
      id: 'id_$url',
      url: url,
      pageTitle: title,
      headers: const {},
      probing: probing,
      capturedAt: 0,
    );

FilterRule rule(String keyword) =>
    FilterRule(id: 'r_$keyword', keyword: keyword, enabled: true);

Future<DownloadsController> _makeDownloads(_FakeGateway gateway) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppSettingsStore.create();
  return DownloadsController(gateway: gateway, settingsStore: store);
}

void main() {
  group('SniffFilterPipeline', () {
    test('isSegmentUrl 识别 .ts/.m4s 单分片', () {
      expect(SniffFilterPipeline.isSegmentUrl('https://a.com/seg1.ts?x=1'), isTrue);
      expect(SniffFilterPipeline.isSegmentUrl('https://a.com/frag.m4s'), isTrue);
      expect(SniffFilterPipeline.isSegmentUrl('https://a.com/master.m3u8'), isFalse);
      expect(SniffFilterPipeline.isSegmentUrl('https://a.com/movie.mp4'), isFalse);
    });

    test('normalizeUrl 去 fragment 且大小写不敏感', () {
      final a = SniffFilterPipeline.normalizeUrl('HTTPS://A.COM/v/1.m3u8#t=10');
      final b = SniffFilterPipeline.normalizeUrl('https://a.com/v/1.m3u8?token=1');
      expect(a.contains('#'), isFalse);
      expect(a, 'https://a.com/v/1.m3u8');
      expect(b, 'https://a.com/v/1.m3u8?token=1');
    });

    test('启用的黑名单隐藏命中项并计数', () {
      final items = [
        item('https://a.com/master.m3u8', title: '正片'),
        item('https://a.com/ad.mp4', title: '广告-15s'),
      ];
      final r = SniffFilterPipeline.filter(
        items: items,
        blacklist: [rule('ad')],
        whitelist: const [],
      );
      expect(r.visible.length, 1);
      expect(r.visible.first.url, 'https://a.com/master.m3u8');
      expect(r.filteredCount, 1);
    });

    test('黑名单规则未启用时不生效', () {
      final items = [item('https://a.com/ad.mp4')];
      final r = SniffFilterPipeline.filter(
        items: items,
        blacklist: [rule('ad')],
        whitelist: const [],
        blacklistEnabled: false,
      );
      expect(r.visible.length, 1);
      expect(r.filteredCount, 0);
    });

    test('启用白名单后仅保留命中项，空白名单视为不过滤', () {
      final items = [
        item('https://a.com/master.m3u8'),
        item('https://a.com/low.mp4'),
      ];
      var r = SniffFilterPipeline.filter(
        items: items,
        blacklist: const [],
        whitelist: const [],
        whitelistEnabled: true,
      );
      expect(r.visible.length, 2);
      r = SniffFilterPipeline.filter(
        items: items,
        blacklist: const [],
        whitelist: [rule('master')],
        whitelistEnabled: true,
      );
      expect(r.visible.length, 1);
      expect(r.visible.first.url, 'https://a.com/master.m3u8');
    });

    test('实时搜索在黑白名单之后作用于可见列表', () {
      final items = [
        item('https://a.com/video/master.m3u8'),
        item('https://a.com/ad.mp4'),
        item('https://a.com/clip.mp4'),
      ];
      final r = SniffFilterPipeline.filter(
        items: items,
        blacklist: [rule('ad')],
        whitelist: const [],
        search: 'video',
      );
      expect(r.visible.length, 1);
      expect(r.visible.first.url, 'https://a.com/video/master.m3u8');
      expect(r.filteredCount, 1);
    });
  });

  group('SniffJsHook', () {
    test('shouldCaptureNative 丢弃 .ts/.m4s 与非法协议', () {
      expect(SniffJsHook.shouldCaptureNative('https://a.com/x.ts'), isFalse);
      expect(SniffJsHook.shouldCaptureNative('https://a.com/x.m4s'), isFalse);
      expect(SniffJsHook.shouldCaptureNative('javascript:alert(1)'), isFalse);
      expect(SniffJsHook.shouldCaptureNative('https://a.com/master.m3u8'), isTrue);
      expect(SniffJsHook.shouldCaptureNative('https://a.com/movie.mp4'), isTrue);
      expect(SniffJsHook.shouldCaptureNative('https://a.com/v.mkv'), isTrue);
    });

    test('shouldCaptureNative 按 Content-Type 识别无后缀流', () {
      expect(
        SniffJsHook.shouldCaptureNative('https://a.com/play',
            mimeType: 'application/vnd.apple.mpegurl'),
        isTrue,
      );
      expect(
        SniffJsHook.shouldCaptureNative('https://a.com/play', mimeType: 'video/mp4'),
        isTrue,
      );
      expect(
        SniffJsHook.shouldCaptureNative('https://a.com/play', mimeType: 'text/html'),
        isFalse,
      );
    });
  });

  group('SniffController', () {
    test('捕获时丢弃 .ts/.m4s 并按规范化 URL 去重', () async {
      final gateway = _FakeGateway();
      final downloads = await _makeDownloads(gateway);
      final controller = SniffController(gateway: gateway, downloads: downloads);
      controller.capture(url: 'https://a.com/seg1.ts');
      controller.capture(url: 'https://a.com/master.m3u8');
      controller.capture(url: 'HTTPS://A.COM/master.m3u8#frag');
      await Future<void>.delayed(Duration.zero);
      expect(controller.visibleItems.length, 1);
      expect(controller.visibleItems.first.url, 'https://a.com/master.m3u8');
    });

    test('探测并发 ≤ 5，全部完成后推荐最长点播流', () async {
      final gateway = _FakeGateway(delayProbe: const Duration(milliseconds: 10));
      final downloads = await _makeDownloads(gateway);
      final controller = SniffController(gateway: gateway, downloads: downloads);
      for (var i = 0; i < 9; i++) {
        gateway.seedSummary('https://a.com/$i.m3u8', duration: (i * 10).toDouble());
        controller.capture(url: 'https://a.com/$i.m3u8');
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(gateway.maxActiveProbes, lessThanOrEqualTo(5));
      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(gateway.probeCount, 9);
      expect(controller.visibleItems.every((i) => !i.probing), isTrue);
      final recommended = controller.visibleItems.where((i) => i.isRecommended).toList();
      expect(recommended.length, 1);
      expect(recommended.first.url, 'https://a.com/8.m3u8');
    });

    test('探测失败标记为无效并从可见列表过滤', () async {
      final gateway = _FakeGateway(throwOnProbe: true);
      final downloads = await _makeDownloads(gateway);
      final controller = SniffController(gateway: gateway, downloads: downloads);
      controller.capture(url: 'https://a.com/ok.m3u8');
      await Future<void>.delayed(Duration.zero);
      expect(controller.visibleItems, isEmpty);
      expect(controller.filterResult.invalidCount, 1);
    });

    test('clearAll 清空候选列表', () async {
      final gateway = _FakeGateway();
      final downloads = await _makeDownloads(gateway);
      final controller = SniffController(gateway: gateway, downloads: downloads);
      controller.capture(url: 'https://a.com/master.m3u8');
      await Future<void>.delayed(Duration.zero);
      expect(controller.visibleItems.length, 1);
      controller.clearAll();
      expect(controller.visibleItems, isEmpty);
    });
  });

  group('SniffDrawerPanel', () {
    testWidgets('清空置灰、捕获后出现条目、下载跳转新建弹窗', (tester) async {
      final gateway = _FakeGateway()..seedSummary('https://a.com/master.m3u8', duration: 2538);
      final downloads = await _makeDownloads(gateway);
      await downloads.init();
      final sniff = SniffController(gateway: gateway, downloads: downloads);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(body: SniffDrawerPanel(sniff: sniff, downloads: downloads)),
        ),
      );
      await tester.pump();

      final clearBtn = tester.widget<TextButton>(
        find.ancestor(of: find.text('清空'), matching: find.byType(TextButton)),
      );
      expect(clearBtn.onPressed, isNull);

      sniff.capture(url: 'https://a.com/master.m3u8', pageTitle: '示例');
      await tester.pump();
      expect(find.text('master.m3u8'), findsOneWidget);
      expect(find.text('示例'), findsOneWidget);

      await tester.tap(find.text('下载'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('taskUrlInput')), findsOneWidget);

      // 点击遮罩关闭新建弹窗
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('taskUrlInput')), findsNothing);

      await tester.tap(find.byKey(const Key('sniffBatchClearBtn')));
      await tester.pumpAndSettle();
      expect(find.text('批量清空嗅探结果？'), findsOneWidget);
      await tester.tap(find.byKey(const Key('sniffBatchClearConfirmBtn')));
      await tester.pumpAndSettle();
      expect(find.text('暂无已嗅探资源，刷新网页或播放视频将重新捕获'), findsOneWidget);
    });

    testWidgets('黑白名单开关与搜索实时过滤列表', (tester) async {
      final gateway = _FakeGateway();
      final downloads = await _makeDownloads(gateway);
      await downloads.init();
      final sniff = SniffController(gateway: gateway, downloads: downloads);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(body: SniffDrawerPanel(sniff: sniff, downloads: downloads)),
        ),
      );
      await tester.pump();

      sniff.capture(url: 'https://a.com/ad.mp4', pageTitle: '广告');
      sniff.capture(url: 'https://a.com/video/master.m3u8', pageTitle: '正片');
      await tester.pumpAndSettle();
      // 默认黑名单含 ad → 命中项被过滤，仅 master 可见
      expect(find.byType(SniffItemRow), findsOneWidget);
      expect(find.text('master.m3u8'), findsOneWidget);

      // 关闭「排除黑名单」→ 两条均可见
      await tester.tap(find.text('排除黑名单'));
      await tester.pumpAndSettle();
      expect(find.byType(SniffItemRow), findsNWidgets(2));

      // 实时搜索过滤
      await tester.enterText(find.byType(TextField).first, 'master');
      await tester.pump();
      expect(find.byType(SniffItemRow), findsOneWidget);
      expect(find.text('master.m3u8'), findsOneWidget);

      // 清空搜索
      await tester.enterText(find.byType(TextField).first, '');
      await tester.pump();
      expect(find.byType(SniffItemRow), findsNWidgets(2));

      // 开启「仅看白名单」：先新增一条启用的白名单规则 video →
      // master.m3u8 命中，ad.mp4 被过滤
      await downloads.addFilterRule(isBlacklist: false, keyword: 'video');
      await tester.pump();
      await tester.tap(find.text('仅看白名单'));
      await tester.pumpAndSettle();
      expect(find.byType(SniffItemRow), findsOneWidget);
      expect(find.text('master.m3u8'), findsOneWidget);
    });
  });
}