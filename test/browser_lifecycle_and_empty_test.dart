import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/browser_empty_state.dart';
import 'package:litedl/features/browser/browser_lifecycle_guard.dart';
import 'package:litedl/features/browser/browser_page.dart';
import 'package:litedl/features/browser/webview_unavailable.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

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

void main() {
  test('shouldBrowserWebViewRun allows running only when tab is active and app resumed', () {
    expect(
      shouldBrowserWebViewRun(tabActive: true, appState: AppLifecycleState.resumed),
      isTrue,
    );
    expect(
      shouldBrowserWebViewRun(tabActive: false, appState: AppLifecycleState.resumed),
      isFalse,
    );
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
    ]) {
      expect(shouldBrowserWebViewRun(tabActive: true, appState: s), isFalse);
    }
  });

  testWidgets('BrowserLifecycleGuard suspends and resumes WebView idempotently on tab and app switch',
      (tester) async {
    var active = true;
    _FakeWebControl? control = _FakeWebControl();
    final guard = BrowserLifecycleGuard(
      isTabActive: () => active,
      control: () => control,
    )..attach();
    addTearDown(guard.detach);

    // 切离嗅探 Tab → 依次暂停媒体、WebView 渲染、JS 定时器（重复 sync 不重发）
    active = false;
    await guard.sync();
    await guard.sync();
    expect(control.calls, ['pauseMedia', 'pause', 'pauseTimers']);
    expect(guard.isSuspended, isTrue);

    // 切回嗅探 Tab 且 App 在前台 → 恢复定时器与 WebView
    active = true;
    await guard.sync();
    await guard.sync();
    expect(
      control.calls,
      ['pauseMedia', 'pause', 'pauseTimers', 'resumeTimers', 'resume'],
    );
    expect(guard.isSuspended, isFalse);

    // 最小化应用（paused -> hidden 连续状态）只触发一次休眠
    control.calls.clear();
    guard.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    guard.didChangeAppLifecycleState(AppLifecycleState.hidden);
    await tester.pump();
    expect(control.calls, ['pauseMedia', 'pause', 'pauseTimers']);

    // 回到前台恢复
    guard.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(
      control.calls,
      ['pauseMedia', 'pause', 'pauseTimers', 'resumeTimers', 'resume'],
    );

    // 卸载 WebView（control 为 null）后复位状态，不抛异常
    active = false;
    await guard.sync();
    expect(guard.isSuspended, isTrue);
    control = null;
    await guard.sync();
    expect(guard.isSuspended, isFalse);
  });

  testWidgets('BrowserPage shows empty placeholder until URL submitted and unmounts on close',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppSettingsStore.create();
    final controller = DownloadsController(
      gateway: FakeDownloadEngineGateway(),
      settingsStore: store,
    );
    await controller.init();
    controller.browserHistory.record('https://example.com/watch/1', title: '测试视频');

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(body: BrowserPage(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BrowserEmptyState), findsOneWidget);
    expect(find.byType(WebViewUnavailable), findsNothing);
    expect(find.text('输入网址开始嗅探'), findsOneWidget);
    expect(find.text('浏览记录 (1)'), findsOneWidget);

    // 点击「输入网址」聚焦顶部输入框
    await tester.tap(find.byKey(const Key('emptyFocusUrlBtn')));
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isNotNull);

    // 提交网址后才挂载 WebView，可通过标签页总览关闭当前页面
    await tester.enterText(find.byType(TextField), 'example.com/video');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.byType(BrowserEmptyState), findsNothing);
    expect(find.byType(WebViewUnavailable), findsOneWidget);

    await tester.tap(find.byKey(const Key('browserTabsBtn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('browserTabClose_tab_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tabsSheetCloseBtn')));
    await tester.pumpAndSettle();

    expect(find.byType(BrowserEmptyState), findsOneWidget);
    expect(find.byType(WebViewUnavailable), findsNothing);
  });

  testWidgets('浏览记录弹窗清空后空态计数同步隐藏', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppSettingsStore.create();
    final controller = DownloadsController(
      gateway: FakeDownloadEngineGateway(),
      settingsStore: store,
    );
    await controller.init();
    controller.browserHistory.record('https://example.com/watch/1', title: '测试视频');

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(body: BrowserPage(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('浏览记录 (1)'), findsOneWidget);

    await tester.tap(find.text('浏览记录 (1)'));
    await tester.pumpAndSettle();
    expect(find.text('清空'), findsOneWidget);
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    // 计数据源是 BrowserHistoryLog 本身，清空后应即时同步（无需重新进入页面）。
    expect(find.text('浏览记录 (1)'), findsNothing);
    expect(find.byKey(const Key('emptyOpenHistoryBtn')), findsNothing);
  });
}
