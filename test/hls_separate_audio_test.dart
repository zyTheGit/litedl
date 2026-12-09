import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/models/proxy_config.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/downloads/task_sheet.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/segmented_control.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AudioTestGateway implements DownloadEngineGateway {
  _AudioTestGateway(this.probeResult);

  final ProbeResult probeResult;
  Map<String, dynamic>? lastCreatePayload;
  String? lastSwitchedVariantUrl;
  String? lastSwitchedAudioUrl;

  @override
  Stream<List<DownloadTask>> get taskUpdates => const Stream.empty();

  @override
  Future<int> getAvailableStorageBytes() async => 0;

  @override
  Future<ProbeResult> probeUrl(
    String url, {
    Map<String, String> headers = const {},
  }) async =>
      probeResult;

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
      'selectedAudioUrl': selectedAudioUrl,
    };
    return DownloadTask(
      id: 't1',
      name: name,
      sourceUrl: sourceUrl,
      sourceType: SourceType.m3u8,
      selectedVariantUrl: selectedVariantUrl,
      qualityLabel: '720p',
      codecLabel: 'H.264',
      variants: probeResult.variants,
      targetFormat: targetFormat,
      headers: headers,
      status: TaskStatus.queued,
      queueOrder: 0,
      totalBytes: 0,
      downloadedBytes: 0,
      totalUnits: 2,
      completedUnits: 0,
      progress: 0,
      speedBytesPerSec: 0,
      selectedAudioUrl: selectedAudioUrl ?? '',
    );
  }

  @override
  Future<void> switchQuality(
    String id,
    String variantUrl, {
    String? selectedAudioUrl,
  }) async {
    lastSwitchedVariantUrl = variantUrl;
    lastSwitchedAudioUrl = selectedAudioUrl;
  }

  @override
  Future<List<DownloadTask>> listTasks() async => const [];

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

Future<DownloadsController> _makeController(
  DownloadEngineGateway gateway, {
  TargetFormat defaultFormat = TargetFormat.mp4,
}) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppSettingsStore.create();
  await store.saveConfig(EngineConfig(defaultFormat: defaultFormat));
  return DownloadsController(gateway: gateway, settingsStore: store);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AudioTrackOption 与 VideoVariant 向后兼容反序列化', () {
    final legacy = VideoVariant.fromMap(const {
      'url': 'https://cdn.org/720.m3u8',
      'qualityLabel': '720p',
      'codecLabel': 'H.264',
    });
    expect(legacy.hasSeparateAudio, isFalse);
    expect(legacy.audioTracks, isEmpty);

    final withAudio = VideoVariant.fromMap(const {
      'url': 'https://video.twimg.com/720.m3u8',
      'qualityLabel': '720p',
      'codecLabel': 'H.264',
      'audioGroupId': 'audio-mp4a',
      'hasSeparateAudio': true,
      'audioTracks': [
        {
          'groupId': 'audio-mp4a',
          'url': 'https://video.twimg.com/audio_es.m3u8',
          'name': 'Spanish',
          'language': 'es',
          'isDefault': false,
          'autoSelect': true,
        },
        {
          'groupId': 'audio-mp4a',
          'url': 'https://video.twimg.com/audio_en.m3u8',
          'name': 'English',
          'language': 'en',
          'isDefault': true,
          'autoSelect': true,
        },
      ],
    });
    expect(withAudio.effectiveHasSeparateAudio, isTrue);
    expect(withAudio.defaultAudioTrack?.url, 'https://video.twimg.com/audio_en.m3u8');
    expect(withAudio.defaultAudioTrack?.displayLabel, 'English · en');
  });

  testWidgets('单独立音轨时隐藏选择器、TS 自动回退 MP4 并透传音轨 URL', (tester) async {
    const probe = ProbeResult(
      sourceUrl: 'https://video.twimg.com/master.m3u8',
      sourceType: SourceType.m3u8,
      isLive: false,
      isDrm: false,
      durationSec: 12,
      totalBytes: 0,
      supportsRange: true,
      suggestedName: 'X_Clip',
      isFmp4: true,
      variants: [
        VideoVariant(
          url: 'https://video.twimg.com/720.m3u8',
          qualityLabel: '720p',
          codecLabel: 'H.264',
          audioGroupId: 'audio-mp4a',
          audioTracks: [
            AudioTrackOption(
              groupId: 'audio-mp4a',
              url: 'https://video.twimg.com/audio.m3u8',
              name: 'Audio',
              language: 'und',
              isDefault: true,
            ),
          ],
        ),
      ],
    );
    final gateway = _AudioTestGateway(probe);
    final controller = await _makeController(gateway, defaultFormat: TargetFormat.ts);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: TaskSheet(
            controller: controller,
            initialUrl: 'https://video.twimg.com/master.m3u8',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('audioTrackSelector')), findsNothing);
    expect(find.byKey(const Key('separateAudioTsHint')), findsOneWidget);

    final segmented = tester.widget<SegmentedControl<TargetFormat>>(
      find.byType(SegmentedControl<TargetFormat>),
    );
    expect(segmented.value, TargetFormat.mp4);
    expect(segmented.options.last.enabled, isFalse);

    await tester.tap(find.byKey(const Key('confirmTaskSheetBtn')));
    await tester.pumpAndSettle();

    expect(gateway.lastCreatePayload?['targetFormat'], TargetFormat.mp4);
    expect(
      gateway.lastCreatePayload?['selectedAudioUrl'],
      'https://video.twimg.com/audio.m3u8',
    );
  });

  testWidgets('多独立音轨时展示选择行并支持切换提交', (tester) async {
    const tracks = [
      AudioTrackOption(
        groupId: 'g1',
        url: 'https://cdn.org/a_en.m3u8',
        name: 'English',
        language: 'en',
        isDefault: true,
      ),
      AudioTrackOption(
        groupId: 'g1',
        url: 'https://cdn.org/a_ja.m3u8',
        name: 'Japanese',
        language: 'ja',
      ),
    ];
    const probe = ProbeResult(
      sourceUrl: 'https://cdn.org/master.m3u8',
      sourceType: SourceType.m3u8,
      isLive: false,
      isDrm: false,
      durationSec: 20,
      totalBytes: 0,
      supportsRange: true,
      suggestedName: 'MultiAudio',
      isFmp4: true,
      variants: [
        VideoVariant(
          url: 'https://cdn.org/1080.m3u8',
          qualityLabel: '1080p',
          codecLabel: 'H.265',
          audioGroupId: 'g1',
          audioTracks: tracks,
        ),
      ],
    );
    final gateway = _AudioTestGateway(probe);
    final controller = await _makeController(gateway);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: TaskSheet(
            controller: controller,
            initialUrl: 'https://cdn.org/master.m3u8',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('audioTrackSelector')), findsOneWidget);
    expect(find.text('English · en'), findsOneWidget);
    expect(find.text('Japanese · ja'), findsOneWidget);

    await tester.tap(find.byKey(const Key('audioTrackOption_1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirmTaskSheetBtn')));
    await tester.pumpAndSettle();

    expect(gateway.lastCreatePayload?['selectedAudioUrl'], 'https://cdn.org/a_ja.m3u8');
  });

  testWidgets('切换画质模式支持更新音轨并提交 selectedAudioUrl', (tester) async {
    const tracks720 = [
      AudioTrackOption(
        groupId: 'g720',
        url: 'https://cdn.org/720_en.m3u8',
        name: 'English',
        language: 'en',
        isDefault: true,
      ),
      AudioTrackOption(
        groupId: 'g720',
        url: 'https://cdn.org/720_zh.m3u8',
        name: 'Chinese',
        language: 'zh',
      ),
    ];
    const tracks1080 = [
      AudioTrackOption(
        groupId: 'g1080',
        url: 'https://cdn.org/1080_en.m3u8',
        name: 'English',
        language: 'en',
        isDefault: true,
      ),
      AudioTrackOption(
        groupId: 'g1080',
        url: 'https://cdn.org/1080_zh.m3u8',
        name: 'Chinese',
        language: 'zh',
      ),
    ];
    final task = DownloadTask(
      id: 'switch-1',
      name: 'SwitchAudio',
      sourceUrl: 'https://cdn.org/master.m3u8',
      sourceType: SourceType.m3u8,
      selectedVariantUrl: 'https://cdn.org/720.m3u8',
      qualityLabel: '720p',
      codecLabel: 'H.264',
      variants: const [
        VideoVariant(
          url: 'https://cdn.org/1080.m3u8',
          qualityLabel: '1080p',
          codecLabel: 'H.265',
          audioGroupId: 'g1080',
          audioTracks: tracks1080,
        ),
        VideoVariant(
          url: 'https://cdn.org/720.m3u8',
          qualityLabel: '720p',
          codecLabel: 'H.264',
          audioGroupId: 'g720',
          audioTracks: tracks720,
        ),
      ],
      targetFormat: TargetFormat.mp4,
      headers: const {},
      status: TaskStatus.paused,
      queueOrder: 0,
      totalBytes: 0,
      downloadedBytes: 0,
      totalUnits: 10,
      completedUnits: 2,
      progress: 0.2,
      speedBytesPerSec: 0,
      selectedAudioUrl: 'https://cdn.org/720_en.m3u8',
      audioLabel: 'English · en',
    );
    const dummyProbe = ProbeResult(
      sourceUrl: 'https://cdn.org/master.m3u8',
      sourceType: SourceType.m3u8,
      isLive: false,
      isDrm: false,
      durationSec: 20,
      totalBytes: 0,
      supportsRange: true,
      suggestedName: 'SwitchAudio',
      isFmp4: true,
      variants: [],
    );
    final gateway = _AudioTestGateway(dummyProbe);
    final controller = await _makeController(gateway);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: TaskSheet(
            controller: controller,
            editingTask: task,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('1080p · H.265'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('audioTrackOption_1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirmTaskSheetBtn')));
    await tester.pumpAndSettle();

    expect(gateway.lastSwitchedVariantUrl, 'https://cdn.org/1080.m3u8');
    expect(gateway.lastSwitchedAudioUrl, 'https://cdn.org/1080_zh.m3u8');
  });
}
