import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/sniff_capture_bridge.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/features/browser/sniff_debug_page.dart';
import 'package:litedl/features/browser/sniff_filter_pipeline.dart';
import 'package:litedl/features/browser/sniff_js_hook.dart';
import 'package:litedl/features/browser/sniff_media_rules.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 探测返回有效摘要，保证准入用例的条目不会被当作无效流过滤。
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

Future<SniffController> _makeSniff() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppSettingsStore.create();
  final gateway = _StubGateway();
  final downloads =
      DownloadsController(gateway: gateway, settingsStore: store);
  return SniffController(gateway: gateway, downloads: downloads);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SniffMediaRules.extensionOf', () {
    test('取路径末段扩展名，忽略查询串与锚点', () {
      expect(SniffMediaRules.extensionOf('https://a.com/v/master.M3U8?t=1'),
          'm3u8');
      expect(SniffMediaRules.extensionOf('https://a.com/a/b/movie.mp4#t=30'),
          'mp4');
      expect(SniffMediaRules.extensionOf('https://a.com/api/play'), '');
      expect(SniffMediaRules.extensionOf('https://a.com/v1.2/master'), '');
      expect(SniffMediaRules.extensionOf('https://a.com/x.'), '');
    });
  });

  group('SniffMediaRules 准入', () {
    test('播放列表与视频容器准入', () {
      for (final url in [
        'https://a.com/master.m3u8',
        'https://cdn.a.com/v/index_720.m3u8?token=abc',
        'https://a.com/movie.mp4',
        'https://a.com/clip.WEBM',
        'https://a.com/x.mkv',
        'https://a.com/live.mpd',
        'https://a.com/a.flv',
      ]) {
        expect(SniffMediaRules.rejectReason(url), isNull, reason: url);
      }
    });

    test('单分片、音频、静态资源与非 HTTP 一律丢弃', () {
      expect(
        SniffMediaRules.rejectReason('https://a.com/seg1.ts'),
        contains('HLS 分片'),
      );
      expect(SniffMediaRules.rejectReason('https://a.com/frag.m4s'), isNotNull);
      expect(SniffMediaRules.rejectReason('https://a.com/bgm.mp3'), isNotNull);
      expect(SniffMediaRules.rejectReason('https://a.com/app.js'), isNotNull);
      expect(
        SniffMediaRules.rejectReason('https://a.com/data.json'),
        contains('静态资源'),
      );
      expect(SniffMediaRules.rejectReason('https://a.com/logo.png'), isNotNull);
      expect(SniffMediaRules.rejectReason('blob:https://a.com/x'), isNotNull);
      expect(SniffMediaRules.rejectReason('javascript:alert(1)'), isNotNull);
    });

    test('无后缀请求必须拿到媒体证据才准入', () {
      // 接口请求：无后缀、无 MIME → 丢弃（这是之前列表噪音的主因）
      expect(
        SniffMediaRules.rejectReason('https://a.com/api/play/info?id=1'),
        contains('无后缀'),
      );
      // 有视频 MIME → 准入
      expect(
        SniffMediaRules.rejectReason(
          'https://a.com/play',
          mimeType: 'application/vnd.apple.mpegurl',
        ),
        isNull,
      );
      expect(
        SniffMediaRules.rejectReason('https://a.com/play',
            mimeType: 'video/mp4; charset=utf-8'),
        isNull,
      );
      // 明确的非媒体 MIME → 丢弃
      expect(
        SniffMediaRules.rejectReason('https://a.com/play',
            mimeType: 'text/html'),
        contains('非视频'),
      );
      expect(
        SniffMediaRules.rejectReason('https://a.com/play',
            mimeType: 'audio/mpeg'),
        contains('音频'),
      );
      // <video>/<source> 的 src：元素上下文可信，允许无后缀
      expect(
        SniffMediaRules.rejectReason('https://a.com/stream/12345',
            fromMediaElement: true),
        isNull,
      );
    });

    test('octet-stream 这类通用 MIME 交还后缀判断', () {
      expect(
        SniffMediaRules.rejectReason('https://a.com/v.mp4',
            mimeType: 'application/octet-stream'),
        isNull,
      );
      expect(
        SniffMediaRules.rejectReason('https://a.com/download',
            mimeType: 'application/octet-stream'),
        isNotNull,
      );
    });

    test('媒体后缀但 MIME 是网页时仍丢弃（软 404）', () {
      expect(
        SniffMediaRules.rejectReason('https://a.com/movie.mp4',
            mimeType: 'text/html'),
        contains('非视频'),
      );
    });

    test('shouldCaptureNative 与规则同口径', () {
      expect(SniffJsHook.shouldCaptureNative('https://a.com/x.ts'), isFalse);
      expect(
          SniffJsHook.shouldCaptureNative('https://a.com/app.js'), isFalse);
      expect(
          SniffJsHook.shouldCaptureNative('https://a.com/master.m3u8'), isTrue);
      expect(
        SniffJsHook.shouldCaptureNative('https://a.com/play',
            mimeType: 'application/vnd.apple.mpegurl'),
        isTrue,
      );
    });

    test('isSegmentUrl 与规则共用分片后缀集合', () {
      expect(SniffFilterPipeline.isSegmentUrl('https://a.com/a.TS?x=1'), isTrue);
      expect(SniffFilterPipeline.isSegmentUrl('https://a.com/m.m3u8'), isFalse);
    });

    test('inferSourceTypeFromUrl 覆盖更多容器', () {
      expect(inferSourceTypeFromUrl('https://a.com/master.m3u8'), 'M3U8');
      expect(inferSourceTypeFromUrl('https://a.com/v.mkv'), 'MKV');
      expect(inferSourceTypeFromUrl('https://a.com/v.webm'), 'WEBM');
      expect(inferSourceTypeFromUrl('https://a.com/api/play'), isNull);
    });
  });

  group('SniffCaptureBridge 准入', () {
    test('JS 上报的静态资源与接口不进候选、不刷调试流水', () async {
      final sniff = await _makeSniff();
      final log = SniffDebugLog();
      final bridge = SniffCaptureBridge(sniff: sniff, log: log);

      bridge.recordJs(
          url: 'https://a.com/api/play/info?id=1', pageTitle: '示例页');
      bridge.recordJs(url: 'https://a.com/static/app.js', pageTitle: '示例页');
      bridge.recordJs(url: 'https://a.com/bgm.mp3', pageTitle: '示例页');
      bridge.recordNative(url: 'https://a.com/api/list', pageTitle: '示例页');

      await Future<void>.delayed(Duration.zero);
      expect(sniff.visibleItems, isEmpty);
      expect(log.length, 0);
    });

    test('m3u8、直出流与 <video> 无后缀源仍入候选', () async {
      final sniff = await _makeSniff();
      final log = SniffDebugLog();
      final bridge = SniffCaptureBridge(sniff: sniff, log: log);

      bridge.recordJs(url: 'https://a.com/master.m3u8', pageTitle: '示例页');
      bridge.recordNative(url: 'https://a.com/movie.mp4', pageTitle: '示例页');
      bridge.recordJs(
        url: 'https://a.com/stream/12345',
        pageTitle: '示例页',
        fromMediaElement: true,
      );

      await Future<void>.delayed(Duration.zero);
      expect(sniff.visibleItems.length, 3);
      expect(
        sniff.visibleItems.map((e) => e.sourceType),
        containsAll(<String?>['M3U8', 'MP4', null]),
      );
      expect(log.length, 3);
    });

    test('近似媒体却被丢弃时留下可诊断原因', () async {
      final sniff = await _makeSniff();
      final log = SniffDebugLog();
      final bridge = SniffCaptureBridge(sniff: sniff, log: log);

      bridge.recordJs(
        url: 'https://a.com/movie.mp4',
        pageTitle: '示例页',
        mimeType: 'text/html',
      );
      bridge.recordJs(url: 'https://a.com/frag.m4s', pageTitle: '示例页');

      expect(sniff.visibleItems, isEmpty);
      expect(log.entries.length, 2);
      expect(log.entries.every((e) => e.kind == SniffDebugKind.jsSkip), isTrue);
      expect(log.entries.first.detail, contains('非视频'));
      expect(log.entries.last.detail, contains('HLS 分片'));
    });
  });
}
