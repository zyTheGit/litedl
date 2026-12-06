import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/sniff_capture_bridge.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/features/browser/sniff_debug_page.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 可控延迟的探测网关：用于确定性复现 clearAll 与在途探测的竞态。
class _DelayedGateway implements DownloadEngineGateway {
  final Completer<SniffSummary> completer = Completer();

  @override
  Future<SniffSummary> probeSniffSummary(
    String url, {
    Map<String, String>? headers,
  }) => completer.future;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('stub gateway');
}

Future<SniffController> _makeSniff(DownloadEngineGateway gateway) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppSettingsStore.create();
  final downloads = DownloadsController(gateway: gateway, settingsStore: store);
  return SniffController(gateway: gateway, downloads: downloads);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P1 嗅探回归', () {
    test('clearAll 后在途探测返回不会写回已清空列表', () async {
      final gateway = _DelayedGateway();
      final sniff = await _makeSniff(gateway);
      final log = SniffDebugLog();
      final bridge = SniffCaptureBridge(sniff: sniff, log: log);

      bridge.recordJs(url: 'https://a.com/master.m3u8', pageTitle: '示例页');
      await Future<void>.delayed(Duration.zero);
      expect(sniff.visibleItems.length, 1);

      sniff.clearAll();
      expect(sniff.visibleItems, isEmpty);

      // 在途探测此时才完成；修复前会执行 _items[0] = ... 抛 RangeError。
      gateway.completer.complete(const SniffSummary(
        sourceUrl: 'https://a.com/master.m3u8',
        sourceType: SourceType.m3u8,
        isLive: false,
        isDrm: false,
        durationSec: 100,
        totalBytes: 1024,
        supportsRange: true,
        qualityLabel: '1080p',
        codecLabel: 'H.264',
        multiVariant: false,
        isEncrypted: false,
      ));
      await Future<void>.delayed(Duration(milliseconds: 10));
      expect(sniff.visibleItems, isEmpty);
    });

    test('recordJs 透传 headers 到候选', () async {
      final gateway = _DelayedGateway();
      final sniff = await _makeSniff(gateway);
      final bridge = SniffCaptureBridge(sniff: sniff, log: SniffDebugLog());

      bridge.recordJs(
        url: 'https://a.com/master.m3u8',
        pageTitle: '示例页',
        headers: const <String, String>{
          'Referer': 'https://a.com/',
          'Cookie': 'sid=1',
          'User-Agent': 'TestUA',
        },
      );
      await Future<void>.delayed(Duration.zero);
      final item = sniff.visibleItems.single;
      expect(item.headers['Referer'], 'https://a.com/');
      expect(item.headers['Cookie'], 'sid=1');
      expect(item.headers['User-Agent'], 'TestUA');
    });

    test('recordNative 合并显式 referer 与完整 headers', () async {
      final gateway = _DelayedGateway();
      final sniff = await _makeSniff(gateway);
      final bridge = SniffCaptureBridge(sniff: sniff, log: SniffDebugLog());

      bridge.recordNative(
        url: 'https://a.com/movie.mp4',
        pageTitle: '示例页',
        referer: 'https://a.com/page',
        headers: const <String, String>{
          'Referer': 'https://should-be-overridden/',
          'Cookie': 'sid=2',
        },
      );
      await Future<void>.delayed(Duration.zero);
      final item = sniff.visibleItems.single;
      expect(item.headers['Referer'], 'https://a.com/page');
      expect(item.headers['Cookie'], 'sid=2');
    });
  });
}
