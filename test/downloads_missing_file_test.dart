import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/app.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/models/proxy_config.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MissingFileGateway implements DownloadEngineGateway {
  _MissingFileGateway(this.tasks);

  List<DownloadTask> tasks;
  Set<String> missing = {};
  final List<String> probedUrls = [];

  static const probeResult = ProbeResult(
    sourceUrl: 'https://cdn.example.org/ep03.mp4',
    sourceType: SourceType.mp4,
    isLive: false,
    isDrm: false,
    durationSec: 0,
    totalBytes: 3000000,
    supportsRange: true,
    suggestedName: '城市航拍',
    isFmp4: false,
    variants: [
      VideoVariant(
        url: 'https://cdn.example.org/ep03.mp4',
        qualityLabel: '原画直链',
        codecLabel: 'UNKNOWN',
      ),
    ],
  );

  @override
  Stream<List<DownloadTask>> get taskUpdates => const Stream.empty();

  @override
  Future<List<DownloadTask>> listTasks() async => tasks;

  @override
  Future<Set<String>> findMissingFiles(List<String> outputPaths) async =>
      outputPaths.where(missing.contains).toSet();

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

  @override
  Future<ProbeResult> probeUrl(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    probedUrls.add(url);
    return probeResult;
  }

  @override
  Future<void> updateConfig(EngineConfig config, {ProxyConfig? proxy}) async {}

  @override
  Future<SystemStatus> checkPermissionsAndBattery() async => const SystemStatus(
        notificationsGranted: true,
        batteryOptimizationIgnored: false,
        isWifiConnected: true,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

const _doneTask = DownloadTask(
  id: 't1',
  name: '城市航拍_已完成',
  sourceUrl: 'https://cdn.example.org/ep03.mp4',
  sourceType: SourceType.mp4,
  selectedVariantUrl: 'https://cdn.example.org/ep03.mp4',
  qualityLabel: '原画直链',
  codecLabel: 'UNKNOWN',
  variants: [],
  targetFormat: TargetFormat.mp4,
  headers: {},
  status: TaskStatus.completed,
  queueOrder: 0,
  totalBytes: 3000000,
  downloadedBytes: 3000000,
  totalUnits: 4,
  completedUnits: 4,
  progress: 1.0,
  speedBytesPerSec: 0,
  outputPath: 'content://downloads/3',
);

Future<DownloadsController> _boot(_MissingFileGateway gateway) async {
  final store = await AppSettingsStore.create();
  return DownloadsController(gateway: gateway, settingsStore: store);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('输出文件丢失在 init 时被识别，结果不变时不重复通知', () async {
    final gateway = _MissingFileGateway([_doneTask])
      ..missing = {'content://downloads/3'};
    final controller = await _boot(gateway);
    var notified = 0;
    controller.addListener(() => notified++);

    await controller.init();
    expect(controller.isOutputMissing('content://downloads/3'), isTrue);

    final before = notified;
    await controller.refreshMissingFiles();
    expect(notified, before, reason: '结果相同不应重新通知');

    gateway.missing = {};
    await controller.refreshMissingFiles();
    expect(controller.isOutputMissing('content://downloads/3'), isFalse);
    expect(notified, greaterThan(before));
  });

  testWidgets('回到前台会重新核对已完成文件', (tester) async {
    final gateway = _MissingFileGateway([_doneTask])
      ..missing = {'content://downloads/3'};
    final controller = await _boot(gateway);
    await controller.init();

    await tester.pumpWidget(LiteDlApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('已完成 (1)'));
    await tester.pumpAndSettle();
    expect(find.text('文件已丢失，可重新下载'), findsOneWidget);

    gateway.missing = {};
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(find.text('文件已丢失，可重新下载'), findsNothing);
  });

  testWidgets('已完成文件丢失时标记并允许按原地址重新下载', (tester) async {
    final gateway = _MissingFileGateway([_doneTask])
      ..missing = {'content://downloads/3'};
    final controller = await _boot(gateway);
    await controller.init();

    await tester.pumpWidget(LiteDlApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('已完成 (1)'));
    await tester.pumpAndSettle();

    expect(find.text('文件已丢失，可重新下载'), findsOneWidget);

    await tester.tap(find.byKey(const Key('primary_t1')));
    await tester.pumpAndSettle();

    expect(find.text('新建下载任务'), findsOneWidget);
    expect(
      find.widgetWithText(TextField, 'https://cdn.example.org/ep03.mp4'),
      findsOneWidget,
    );
    // 预填后自动触发探测，不要求用户重新粘贴。
    expect(gateway.probedUrls, contains('https://cdn.example.org/ep03.mp4'));
  });
}
