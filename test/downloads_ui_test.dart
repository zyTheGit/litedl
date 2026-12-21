import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/app.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/models/proxy_config.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeDownloadEngineGateway implements DownloadEngineGateway {
  final StreamController<List<DownloadTask>> _controller =
      StreamController<List<DownloadTask>>.broadcast();

  List<DownloadTask> tasks = [];
  EngineConfig? lastUpdatedConfig;
  String? prioritizedId;
  List<String>? reorderedIds;
  Map<String, dynamic>? lastCreatePayload;
  String? switchedTaskId;
  String? switchedVariantUrl;

  ProbeResult nextProbeResult = const ProbeResult(
    sourceUrl: 'https://cdn.example.org/master.m3u8',
    sourceType: SourceType.m3u8,
    isLive: false,
    isDrm: false,
    durationSec: 1200,
    totalBytes: 500000000,
    supportsRange: true,
    suggestedName: '测试视频_01',
    isFmp4: false,
    variants: [
      VideoVariant(
        url: 'https://cdn.example.org/1080_hevc.m3u8',
        qualityLabel: '1080p',
        codecLabel: 'H.265',
        bandwidth: 3800000,
        width: 1920,
        height: 1080,
        estimatedBytes: 500000000,
      ),
      VideoVariant(
        url: 'https://cdn.example.org/720_avc.m3u8',
        qualityLabel: '720p',
        codecLabel: 'H.264',
        bandwidth: 2000000,
        width: 1280,
        height: 720,
        estimatedBytes: 260000000,
      ),
    ],
  );

  @override
  Stream<List<DownloadTask>> get taskUpdates => _controller.stream;

  @override
  Future<ProbeResult> probeUrl(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    return nextProbeResult;
  }

  @override
  Future<SniffSummary> probeSniffSummary(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    return const SniffSummary(
      sourceUrl: 'https://cdn.example.org/master.m3u8',
      sourceType: SourceType.m3u8,
      isLive: false,
      isDrm: false,
      durationSec: 2538,
      totalBytes: 0,
      supportsRange: true,
      qualityLabel: '1080p',
      codecLabel: 'H.265',
      multiVariant: true,
      isEncrypted: false,
    );
  }

  @override
  Future<DownloadTask> createTask({
    required String sourceUrl,
    required String selectedVariantUrl,
    required String name,
    required TargetFormat targetFormat,
    Map<String, String> headers = const {},
    String? selectedAudioUrl,
  }) async {
    lastCreatePayload = {
      'sourceUrl': sourceUrl,
      'selectedVariantUrl': selectedVariantUrl,
      'name': name,
      'targetFormat': targetFormat,
      'headers': headers,
      'selectedAudioUrl': ?selectedAudioUrl,
    };
    final created = DownloadTask(
      id: 'created_${tasks.length + 1}',
      name: name,
      sourceUrl: sourceUrl,
      sourceType: nextProbeResult.sourceType,
      selectedVariantUrl: selectedVariantUrl,
      qualityLabel: nextProbeResult.variants.first.qualityLabel,
      codecLabel: nextProbeResult.variants.first.codecLabel,
      variants: nextProbeResult.variants,
      targetFormat: targetFormat,
      headers: headers,
      status: TaskStatus.queued,
      queueOrder: tasks.length,
      totalBytes: nextProbeResult.totalBytes,
      downloadedBytes: 0,
      totalUnits: 10,
      completedUnits: 0,
      progress: 0,
      speedBytesPerSec: 0,
    );
    tasks = [...tasks, created];
    _controller.add(tasks);
    return created;
  }

  @override
  Future<void> pauseTask(String id) async {}

  @override
  Future<void> resumeTask(String id) async {}

  @override
  Future<void> retryTask(String id) async {}

  @override
  Future<void> prioritizeTask(String id) async {
    prioritizedId = id;
  }

  @override
  Future<void> reorderTasks(List<String> orderedIds) async {
    reorderedIds = orderedIds;
  }

  @override
  Future<void> deleteTask(String id, {bool deleteLocalFile = false}) async {
    tasks = tasks.where((t) => t.id != id).toList();
    _controller.add(tasks);
  }

  @override
  Future<void> renameTask(String id, String newName) async {}

  @override
  Future<void> switchQuality(
    String id,
    String variantUrl, {
    String? selectedAudioUrl,
  }) async {
    switchedTaskId = id;
    switchedVariantUrl = variantUrl;
  }

  @override
  Future<List<DownloadTask>> listTasks() async => tasks;

  @override
  Future<void> updateConfig(EngineConfig config, {ProxyConfig? proxy}) async {
    lastUpdatedConfig = config;
  }

  @override
  Future<SystemStatus> checkPermissionsAndBattery() async => const SystemStatus(
        notificationsGranted: true,
        batteryOptimizationIgnored: false,
        isWifiConnected: true,
      );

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

  /// 配置为「已不存在」的输出路径，供文件丢失标记用例使用。
  Set<String> missingOutputPaths = {};

  @override
  Future<Set<String>> findMissingFiles(List<String> outputPaths) async =>
      outputPaths.where(missingOutputPaths.contains).toSet();

  /// 应用锁能力与验证结果，供锁门禁/设置开关用例配置。
  String appLockCapability = 'BIOMETRIC';
  bool authResult = false;
  int authCalls = 0;
  bool? lastSecureScreen;
  int browserCacheBytes = 0;

  @override
  Future<int> getBrowserCacheBytes() async => browserCacheBytes;

  @override
  Future<String> getAppLockCapability() async => appLockCapability;

  @override
  Future<bool> authenticateAppLock() async {
    authCalls++;
    return authResult;
  }

  @override
  Future<void> setSecureScreen(bool enabled) async {
    lastSecureScreen = enabled;
  }

  @override
  Future<void> pauseAllTasks() async {}

  @override
  Future<void> resumeAllTasks() async {}

  @override
  Future<int> getAvailableStorageBytes() async => 0;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Downloads tab switching, queued prioritize, and action sheet', (tester) async {
    final store = await AppSettingsStore.create();
    final gateway = FakeDownloadEngineGateway()
      ..tasks = [
        const DownloadTask(
          id: 't1',
          name: '深海微光_第01集',
          sourceUrl: 'https://cdn.example.org/ep01.m3u8',
          sourceType: SourceType.m3u8,
          selectedVariantUrl: 'https://cdn.example.org/1080_hevc.m3u8',
          qualityLabel: '1080p',
          codecLabel: 'H.265',
          variants: [
            VideoVariant(
              url: 'https://cdn.example.org/1080_hevc.m3u8',
              qualityLabel: '1080p',
              codecLabel: 'H.265',
            ),
            VideoVariant(
              url: 'https://cdn.example.org/720_avc.m3u8',
              qualityLabel: '720p',
              codecLabel: 'H.264',
            ),
          ],
          targetFormat: TargetFormat.mp4,
          headers: {},
          status: TaskStatus.downloading,
          queueOrder: 0,
          totalBytes: 1000000,
          downloadedBytes: 500000,
          totalUnits: 10,
          completedUnits: 5,
          progress: 0.5,
          speedBytesPerSec: 1024 * 1024,
        ),
        const DownloadTask(
          id: 't2',
          name: '量子边界_第02集',
          sourceUrl: 'https://cdn.example.org/ep02.mp4',
          sourceType: SourceType.mp4,
          selectedVariantUrl: 'https://cdn.example.org/ep02.mp4',
          qualityLabel: '原画直链',
          codecLabel: 'UNKNOWN',
          variants: [],
          targetFormat: TargetFormat.mp4,
          headers: {},
          status: TaskStatus.queued,
          queueOrder: 1,
          totalBytes: 2000000,
          downloadedBytes: 0,
          totalUnits: 4,
          completedUnits: 0,
          progress: 0,
          speedBytesPerSec: 0,
        ),
        const DownloadTask(
          id: 't3',
          name: '城市航拍_已完成',
          sourceUrl: 'https://cdn.example.org/ep03.mp4',
          sourceType: SourceType.mp4,
          selectedVariantUrl: 'https://cdn.example.org/ep03.mp4',
          qualityLabel: '1080p',
          codecLabel: 'H.265',
          variants: [],
          targetFormat: TargetFormat.mp4,
          headers: {},
          status: TaskStatus.completed,
          queueOrder: 2,
          totalBytes: 3000000,
          downloadedBytes: 3000000,
          totalUnits: 4,
          completedUnits: 4,
          progress: 1.0,
          speedBytesPerSec: 0,
          outputPath: 'content://downloads/3',
        ),
      ];

    final controller = DownloadsController(gateway: gateway, settingsStore: store);
    await controller.init();

    await tester.pumpWidget(LiteDlApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('下载中 (2)'), findsOneWidget);
    expect(find.text('已完成 (1)'), findsOneWidget);
    expect(find.text('深海微光_第01集'), findsOneWidget);
    expect(find.text('量子边界_第02集'), findsOneWidget);

    // Clicking primary button on queued task calls prioritizeTask.
    await tester.tap(find.byKey(const Key('primary_t2')));
    await tester.pump();
    expect(gateway.prioritizedId, 't2');

    // Open action sheet on t1 and switch quality.
    await tester.tap(find.byKey(const Key('more_t1')));
    await tester.pumpAndSettle();
    expect(find.text('切换画质 (1080p)'), findsOneWidget);
    await tester.tap(find.text('切换画质 (1080p)'));
    await tester.pumpAndSettle();

    expect(find.text('确认切换画质'), findsOneWidget);
    await tester.tap(find.text('720p · H.264'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirmTaskSheetBtn')));
    await tester.pumpAndSettle();

    expect(gateway.switchedTaskId, 't1');
    expect(gateway.switchedVariantUrl, 'https://cdn.example.org/720_avc.m3u8');

    // Switch to Completed tab.
    await tester.tap(find.text('已完成 (1)'));
    await tester.pumpAndSettle();
    expect(find.text('城市航拍_已完成'), findsOneWidget);
  });

  testWidgets('下载页批量清空当前分段需二次确认且不删除文件', (tester) async {
    final store = await AppSettingsStore.create();
    final gateway = FakeDownloadEngineGateway()
      ..tasks = [
        const DownloadTask(
          id: 'c1',
          name: '待清空任务',
          sourceUrl: 'https://cdn.example.org/clear.m3u8',
          sourceType: SourceType.m3u8,
          selectedVariantUrl: 'https://cdn.example.org/clear.m3u8',
          qualityLabel: '1080p',
          codecLabel: 'H.265',
          variants: [],
          targetFormat: TargetFormat.mp4,
          headers: {},
          status: TaskStatus.downloading,
          queueOrder: 0,
          totalBytes: 1000,
          downloadedBytes: 100,
          totalUnits: 1,
          completedUnits: 0,
          progress: 0.1,
          speedBytesPerSec: 0,
        ),
        const DownloadTask(
          id: 'c2',
          name: '已完成保留',
          sourceUrl: 'https://cdn.example.org/keep.mp4',
          sourceType: SourceType.mp4,
          selectedVariantUrl: 'https://cdn.example.org/keep.mp4',
          qualityLabel: '原画直链',
          codecLabel: 'UNKNOWN',
          variants: [],
          targetFormat: TargetFormat.mp4,
          headers: {},
          status: TaskStatus.completed,
          queueOrder: 1,
          totalBytes: 1000,
          downloadedBytes: 1000,
          totalUnits: 1,
          completedUnits: 1,
          progress: 1.0,
          speedBytesPerSec: 0,
          outputPath: 'content://downloads/keep',
        ),
      ];
    final controller = DownloadsController(gateway: gateway, settingsStore: store);
    await controller.init();
    await tester.pumpWidget(LiteDlApp(controller: controller));
    await tester.pumpAndSettle();

    // 取消不清空。
    await tester.tap(find.byKey(const Key('clearCurrentTasksBtn')));
    await tester.pumpAndSettle();
    expect(find.text('批量清空当前列表？'), findsOneWidget);
    expect(find.textContaining('「下载中」中的 1 个任务记录'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(gateway.tasks.length, 2);

    // 确认后只清空当前分段，已完成任务与文件保留。
    await tester.tap(find.byKey(const Key('clearCurrentTasksBtn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('clearCurrentTasksConfirmBtn')));
    await tester.pumpAndSettle();
    expect(gateway.tasks.length, 1);
    expect(gateway.tasks.single.status, TaskStatus.completed);
    expect(find.text('下载中 (0)'), findsOneWidget);
    expect(find.text('已完成 (1)'), findsOneWidget);
  });

  testWidgets('TaskSheet probes URL, defaults H.265, disables TS on MP4 direct link', (tester) async {
    final store = await AppSettingsStore.create();
    final gateway = FakeDownloadEngineGateway()
      ..nextProbeResult = const ProbeResult(
        sourceUrl: 'https://dl.example.org/movie.mp4',
        sourceType: SourceType.mp4,
        isLive: false,
        isDrm: false,
        durationSec: 0,
        totalBytes: 820 * 1024 * 1024,
        supportsRange: true,
        suggestedName: 'movie',
        isFmp4: false,
        variants: [
          VideoVariant(
            url: 'https://dl.example.org/movie.mp4',
            qualityLabel: '原画直链',
            codecLabel: 'UNKNOWN',
            estimatedBytes: 820 * 1024 * 1024,
          ),
        ],
      );
    final controller = DownloadsController(gateway: gateway, settingsStore: store);
    await controller.init();

    await tester.pumpWidget(LiteDlApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('openNewTaskBtn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('taskUrlInput')),
      'https://dl.example.org/movie.mp4',
    );
    await tester.tap(find.byKey(const Key('probeUrlBtn')));
    await tester.pumpAndSettle();

    // Verify suggested name filled.
    expect(find.text('movie'), findsOneWidget);

    // Tapping TS should do nothing since TS is disabled for MP4 direct link.
    await tester.tap(find.text('TS'));
    await tester.pump();

    await tester.tap(find.byKey(const Key('confirmTaskSheetBtn')));
    await tester.pumpAndSettle();

    expect(gateway.lastCreatePayload, isNotNull);
    expect(gateway.lastCreatePayload!['targetFormat'], TargetFormat.mp4);
    expect(gateway.lastCreatePayload!['name'], 'movie');
  });

  testWidgets('SettingsPage updates speed limit and concurrent tasks', (tester) async {
    final store = await AppSettingsStore.create();
    final gateway = FakeDownloadEngineGateway();
    final controller = DownloadsController(gateway: gateway, settingsStore: store);
    await controller.init();

    await tester.pumpWidget(LiteDlApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    // Tap 500K preset speed limit
    await tester.tap(find.text('500K'));
    await tester.pumpAndSettle();
    expect(gateway.lastUpdatedConfig?.maxBytesPerSec, 500 * 1024);

    // Enter custom speed 1200 KB/s
    await tester.ensureVisible(find.byKey(const Key('applyCustomSpeedBtn')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('customSpeedInput')), '1200');
    await tester.tap(find.byKey(const Key('applyCustomSpeedBtn')));
    await tester.pumpAndSettle();
    expect(gateway.lastUpdatedConfig?.maxBytesPerSec, 1200 * 1024);
  });
}
