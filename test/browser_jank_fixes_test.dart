import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/app.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/models/proxy_config.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/browser_lifecycle_guard.dart';
import 'package:litedl/features/browser/browser_web_settings.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/features/browser/sniff_drawer.dart';
import 'package:litedl/features/browser/sniff_item_row.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/player/inline_video_preview.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemGateway implements DownloadEngineGateway {
  final StreamController<List<DownloadTask>> updates =
      StreamController<List<DownloadTask>>.broadcast();
  List<DownloadTask> currentTasks = const [];

  @override
  Stream<List<DownloadTask>> get taskUpdates => updates.stream;

  @override
  Future<List<DownloadTask>> listTasks() async => currentTasks;

  @override
  Future<SystemStatus> checkPermissionsAndBattery() async => const SystemStatus(
        notificationsGranted: true,
        batteryOptimizationIgnored: true,
        isWifiConnected: true,
      );

  @override
  Future<void> updateConfig(
    EngineConfig config, {
    ProxyConfig? proxy,
  }) async {}

  @override
  Future<bool> hasSaveDirAccess(String saveDirUri) async => true;

  @override
  Future<SniffSummary> probeSniffSummary(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    return SniffSummary(
      sourceUrl: url,
      sourceType: SourceType.m3u8,
      isLive: false,
      isDrm: false,
      durationSec: 120,
      totalBytes: 1024 * 1024,
      supportsRange: true,
      qualityLabel: '1080p',
      codecLabel: 'H.265',
      multiVariant: false,
      isEncrypted: false,
    );
  }

  @override
  Future<ProbeResult> probeUrl(
    String url, {
    Map<String, String> headers = const {},
  }) =>
      throw UnimplementedError();

  @override
  Future<DownloadTask> createTask({
    required String sourceUrl,
    required String selectedVariantUrl,
    required String name,
    required TargetFormat targetFormat,
    Map<String, String> headers = const {},
    String? selectedAudioUrl,
  }) =>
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
  Future<void> openBatteryOptimizationSettings() async {}

  @override
  Future<void> openExternalPlayer(String outputPath) async {}

  @override
  Future<void> shareFile(String outputPath) async {}

  @override
  Future<String?> pickSaveDirectory() async => null;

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

class _FakeWebControl implements BrowserWebViewControl {
  final List<String> calls = [];

  @override
  Future<void> pauseMedia() async => calls.add('pauseMedia');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> pauseTimers() async => calls.add('pauseTimers');

  @override
  Future<void> resumeTimers() async => calls.add('resumeTimers');

  @override
  Future<void> resume() async => calls.add('resume');
}

class _SpyPreviewPlayer implements PreviewPlayer {
  final ValueNotifier<PreviewPlayerValue> _state =
      ValueNotifier(const PreviewPlayerValue());
  final List<String> calls = [];
  int initializeCount = 0;

  @override
  ValueListenable<PreviewPlayerValue> get state => _state;

  @override
  Future<void> initialize() async {
    initializeCount++;
    _state.value = _state.value.copyWith(
      initialized: true,
      duration: const Duration(seconds: 90),
    );
  }

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> seekTo(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setPlaybackSpeed(double speed) async {}

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  @override
  Widget buildView({BoxFit fit = BoxFit.contain, double? aspectRatioOverride}) =>
      const SizedBox.expand(key: Key('spyVideoView'));

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    _state.dispose();
  }
}

DownloadTask _sampleTask(String id, {int downloadedBytes = 100}) {
  return DownloadTask(
    id: id,
    name: 'video_$id',
    sourceUrl: 'https://example.com/$id.mp4',
    sourceType: SourceType.mp4,
    selectedVariantUrl: 'https://example.com/$id.mp4',
    qualityLabel: '1080p',
    codecLabel: 'H.264',
    variants: const [],
    targetFormat: TargetFormat.mp4,
    headers: const {},
    status: TaskStatus.downloading,
    queueOrder: 0,
    totalBytes: 1000,
    downloadedBytes: downloadedBytes,
    totalUnits: 1,
    completedUnits: 0,
    progress: downloadedBytes / 1000.0,
    speedBytesPerSec: 128,
  );
}

Future<DownloadsController> _makeController(_MemGateway gateway) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppSettingsStore.create();
  final ctrl = DownloadsController(gateway: gateway, settingsStore: store);
  await ctrl.init();
  return ctrl;
}

void main() {
  test('buildAppTheme instances are value-equal across calls', () {
    expect(buildAppTheme(Brightness.light), equals(buildAppTheme(Brightness.light)));
    expect(buildAppTheme(Brightness.dark), equals(buildAppTheme(Brightness.dark)));
    expect(buildBrowserSettings(isDark: true).useHybridComposition, isFalse);
  });

  test('DownloadsController deduplicates identical snapshots and versions filter rules', () async {
    final gateway = _MemGateway();
    final ctrl = await _makeController(gateway);
    addTearDown(ctrl.dispose);

    var ctrlTicks = 0;
    var ruleTicks = 0;
    ctrl.addListener(() => ctrlTicks++);
    ctrl.filterRulesListenable.addListener(() => ruleTicks++);

    final t1 = _sampleTask('1', downloadedBytes: 200);
    gateway.updates.add([t1]);
    await Future<void>.delayed(Duration.zero);
    expect(ctrlTicks, 1);
    expect(ruleTicks, 0);

    // 重复相同快照不触发 notifyListeners
    gateway.updates.add([_sampleTask('1', downloadedBytes: 200)]);
    await Future<void>.delayed(Duration.zero);
    expect(ctrlTicks, 1);

    // 进度变化会正常通知
    gateway.updates.add([_sampleTask('1', downloadedBytes: 400)]);
    await Future<void>.delayed(Duration.zero);
    expect(ctrlTicks, 2);
    expect(ruleTicks, 0);

    await ctrl.addFilterRule(isBlacklist: false, keyword: 'movie');
    final ruleId = ctrl.whitelist.last.id;
    await ctrl.toggleFilterRule(isBlacklist: false, id: ruleId);
    await ctrl.removeFilterRule(isBlacklist: false, id: ruleId);
    expect(ruleTicks, 3);
  });

  testWidgets('LiteDlApp skips MaterialApp rebuild on non-theme updates', (tester) async {
    final gateway = _MemGateway();
    final ctrl = await _makeController(gateway);
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(LiteDlApp(controller: ctrl));
    await tester.pump();
    final initialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));

    gateway.updates.add([_sampleTask('1', downloadedBytes: 300)]);
    await tester.pump();
    expect(
      identical(tester.widget<MaterialApp>(find.byType(MaterialApp)), initialApp),
      isTrue,
    );

    await ctrl.setThemeMode(ThemeMode.light);
    await tester.pump();
    final updatedApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(identical(updatedApp, initialApp), isFalse);
    expect(updatedApp.themeMode, ThemeMode.light);
  });

  test('SniffController.filterResult caches until items, search, toggle or rules change', () async {
    final gateway = _MemGateway();
    final ctrl = await _makeController(gateway);
    addTearDown(ctrl.dispose);
    final sniff = SniffController(gateway: gateway, downloads: ctrl);
    addTearDown(sniff.dispose);

    sniff.capture(url: 'https://cdn.example.com/a.m3u8');
    final r1 = sniff.filterResult;
    final r2 = sniff.filterResult;
    expect(identical(r1, r2), isTrue);

    sniff.setSearch('a');
    final r3 = sniff.filterResult;
    expect(identical(r2, r3), isFalse);

    sniff.setSearch('');
    await Future<void>.delayed(Duration.zero);
    final r4 = sniff.filterResult;
    await ctrl.addFilterRule(isBlacklist: false, keyword: 'cdn');
    final r5 = sniff.filterResult;
    expect(identical(r4, r5), isFalse);
  });

  testWidgets('SniffDrawerPanel lazily builds rows rather than shrinking all items', (tester) async {
    final gateway = _MemGateway();
    final ctrl = await _makeController(gateway);
    addTearDown(ctrl.dispose);
    final sniff = SniffController(gateway: gateway, downloads: ctrl);
    addTearDown(sniff.dispose);

    for (var i = 0; i < 80; i++) {
      sniff.capture(url: 'https://cdn.example.com/v$i.m3u8', pageTitle: 'Video $i');
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.dark),
        home: Scaffold(body: SniffDrawerPanel(sniff: sniff, downloads: ctrl)),
      ),
    );
    await tester.pumpAndSettle();

    final renderedRows = tester.widgetList(find.byType(SniffItemRow)).length;
    expect(renderedRows, greaterThan(0));
    expect(renderedRows, lessThan(20));
  });

  testWidgets('BrowserLifecycleGuard suspends when overlay drawer opens', (tester) async {
    var overlayOpen = false;
    final control = _FakeWebControl();
    final guard = BrowserLifecycleGuard(
      isTabActive: () => true,
      control: () => control,
      isOverlayOpen: () => overlayOpen,
    )..attach();
    addTearDown(guard.detach);

    expect(
      shouldBrowserWebViewRun(
        tabActive: true,
        appState: AppLifecycleState.resumed,
        overlayOpen: true,
      ),
      isFalse,
    );

    overlayOpen = true;
    await guard.sync();
    expect(guard.isSuspended, isTrue);
    expect(control.calls, ['pauseMedia', 'pause', 'pauseTimers']);

    overlayOpen = false;
    await guard.sync();
    expect(guard.isSuspended, isFalse);
    expect(control.calls, ['pauseMedia', 'pause', 'pauseTimers', 'resumeTimers', 'resume']);
  });

  testWidgets('InlineVideoPreview defers init across dialog enter and pauses on close', (tester) async {
    final spy = _SpyPreviewPlayer();
    late BuildContext rootCtx;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.dark),
        home: Builder(
          builder: (context) {
            rootCtx = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    unawaited(
      showDialog<void>(
        context: rootCtx,
        builder: (_) => Dialog(
          child: InlineVideoPreview(
            url: 'https://cdn.example.com/master.m3u8',
            builder: (_, {headers = const {}}) => spy,
          ),
        ),
      ),
    );
    await tester.pump();
    // 入场过渡未完成前不触发重型播放器初始化
    expect(spy.initializeCount, 0);

    await tester.pumpAndSettle();
    expect(spy.initializeCount, 1);
    expect(find.byKey(const Key('spyVideoView')), findsOneWidget);

    Navigator.of(rootCtx).pop();
    await tester.pump(const Duration(milliseconds: 16));
    expect(spy.calls, contains('pause'));
    expect(find.byKey(const Key('spyVideoView')), findsNothing);

    await tester.pumpAndSettle();
  });
}
