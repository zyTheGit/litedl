import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/downloads/failure_detail_sheet.dart';
import 'package:litedl/features/downloads/task_action_sheet.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

/// 真实场景里的失败文案：长、含英文底层异常、带括号补充说明。
const _longError =
    '重封装失败：Error during stop(), muxer would not accept the last sample '
    'because the codec specific data was missing（临时分片已保留，可重试或改选 TS 导出）';

DownloadTask _failedTask({String error = _longError}) {
  return DownloadTask(
    id: 'task_failed_1',
    name: 'stream_110k_48k_416x234',
    sourceUrl: 'https://cdn.example.org/test_001/stream_110k_48k_416x234.m3u8',
    sourceType: SourceType.m3u8,
    selectedVariantUrl: 'https://cdn.example.org/test_001/stream.m3u8',
    qualityLabel: '默认画质',
    codecLabel: 'H.264',
    variants: const [],
    targetFormat: TargetFormat.mp4,
    headers: const {},
    status: TaskStatus.failed,
    queueOrder: 0,
    totalBytes: 9125468,
    downloadedBytes: 9125468,
    totalUnits: 51,
    completedUnits: 51,
    progress: 1.0,
    speedBytesPerSec: 0,
    errorMsg: error,
    createdAt: 1765000000000,
    updatedAt: 1765000000000,
  );
}

Future<DownloadsController> _controller() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppSettingsStore.create();
  final controller = DownloadsController(
    gateway: FakeDownloadEngineGateway(),
    settingsStore: store,
  );
  await controller.init();
  return controller;
}

Widget _host(void Function(BuildContext ctx) open) {
  return MaterialApp(
    theme: buildAppTheme(Brightness.light),
    home: Scaffold(
      body: Builder(
        builder: (ctx) => Center(
          child: TextButton(
            onPressed: () => open(ctx),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  /// 面板内容较高，用大视口避免被 86% 高度上限截断导致按钮不可见。
  void useLargeView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('失败行保持单行并提供「详情」入口', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 260,
              child: FailureReasonLine(
                message: _longError,
                onTap: () => tapped++,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('详情'), findsOneWidget);
    // 文案被截断：Text 的 maxLines 必须为 1，否则会把整行撑高挤出布局
    final text = tester.widget<Text>(find.text(_longError));
    expect(text.maxLines, 1);

    await tester.tap(find.text('详情'));
    expect(tapped, 1);
  });

  testWidgets('失败详情展示完整错误、处置建议，并可复制诊断信息', (tester) async {
    useLargeView(tester);
    final controller = await _controller();
    final task = _failedTask();

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(
      _host(
        (ctx) => showFailureDetailSheet(
          ctx,
          task: task,
          controller: controller,
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('失败详情'), findsOneWidget);

    // 关键：列表里被省略号截掉的原文，在详情里必须一字不差
    final detailText = tester.widget<SelectableText>(
      find.byKey(const Key('failureDetailText')),
    );
    expect(detailText.data, _longError);

    // 命中 `Missing codec specific data` → 给出 MP4 封装相关的处置建议
    expect(find.text('可能原因'), findsOneWidget);
    expect(find.textContaining('MKV'), findsWidgets);

    // 地址可追溯
    expect(find.text(task.sourceUrl), findsOneWidget);

    await tester.tap(find.byKey(const Key('copyFailureDetailBtn')));
    await tester.pump();

    expect(copied, isNotNull);
    expect(copied, contains('LiteDL 任务失败详情'));
    expect(copied, contains(task.name));
    expect(copied, contains(task.sourceUrl));
    expect(copied, contains(_longError));
    expect(copied, contains('51 / 51 分片'));
  });

  testWidgets('未记录错误时详情给出兜底文案，不显示可能原因', (tester) async {
    useLargeView(tester);
    final controller = await _controller();
    final task = _failedTask(error: '   ');

    await tester.pumpWidget(
      _host(
        (ctx) => showFailureDetailSheet(
          ctx,
          task: task,
          controller: controller,
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final detailText = tester.widget<SelectableText>(
      find.byKey(const Key('failureDetailText')),
    );
    expect(detailText.data, '下载失败（未记录错误信息）');
    expect(find.text('可能原因'), findsNothing);
  });

  testWidgets('更多操作面板对失败任务提供「查看失败详情」并跳转', (tester) async {
    useLargeView(tester);
    final controller = await _controller();
    final task = _failedTask();

    await tester.pumpWidget(
      _host((ctx) => showTaskActionSheet(ctx, controller, task)),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('查看失败详情'), findsOneWidget);

    await tester.tap(find.text('查看失败详情'));
    await tester.pumpAndSettle();

    expect(find.text('失败详情'), findsOneWidget);
    expect(find.text('错误信息'), findsOneWidget);
  });

  testWidgets('真机实际文案 Error during stop() 也能给出处置建议', (tester) async {
    useLargeView(tester);
    final controller = await _controller();
    // 真机上这条失败任务记下的原文，既没有 -1007 也没有 codec specific data。
    final task = _failedTask(
      error: '重封装失败：Error during stop(), muxer would have stopped already'
          '（临时分片已保留，可重试或改选 TS 导出）',
    );

    await tester.pumpWidget(
      _host(
        (ctx) => showFailureDetailSheet(
          ctx,
          task: task,
          controller: controller,
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('可能原因'), findsOneWidget);
    expect(find.textContaining('MKV'), findsWidgets);
  });

  testWidgets('已完成任务的操作面板不出现失败详情入口', (tester) async {
    useLargeView(tester);
    final controller = await _controller();
    final task = DownloadTask(
      id: 'task_done',
      name: '成片.mkv',
      sourceUrl: 'https://cdn.example.org/a.m3u8',
      sourceType: SourceType.m3u8,
      selectedVariantUrl: '',
      qualityLabel: '默认画质',
      codecLabel: 'H.264',
      variants: const [],
      targetFormat: TargetFormat.mkv,
      headers: const {},
      status: TaskStatus.completed,
      queueOrder: 0,
      totalBytes: 100,
      downloadedBytes: 100,
      totalUnits: 1,
      completedUnits: 1,
      progress: 1.0,
      speedBytesPerSec: 0,
      outputPath: '/storage/emulated/0/Download/LiteDL/成片.mkv',
    );

    await tester.pumpWidget(
      _host((ctx) => showTaskActionSheet(ctx, controller, task)),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('查看失败详情'), findsNothing);
    expect(find.text('分享文件'), findsOneWidget);
  });
}
