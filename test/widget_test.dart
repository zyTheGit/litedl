import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/app.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

void main() {
  testWidgets('App boots to Downloads tab and navigates all 3 tabs', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppSettingsStore.create();
    final gateway = FakeDownloadEngineGateway();
    final controller = DownloadsController(gateway: gateway, settingsStore: store);
    await controller.init();

    await tester.pumpWidget(LiteDlApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('下载'), findsWidgets);
    await tester.tap(find.text('嗅探'));
    await tester.pumpAndSettle();
    // M3 起嗅探页为内置浏览器：顶栏含计数入口
    expect(find.text('嗅探结果 (0)'), findsOneWidget);

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settingsAnchorBar')), findsOneWidget);
    expect(find.byKey(const Key('settingsPanelDownload')), findsOneWidget);
  });

  testWidgets('系统栏隐藏（沉浸式播放器）时主壳布局不随 padding 归零抖动', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppSettingsStore.create();
    final controller = DownloadsController(
      gateway: FakeDownloadEngineGateway(),
      settingsStore: store,
    );
    await controller.init();

    // 系统栏可见：padding 与 viewPadding 一致（状态栏 24dp、手势条 24dp）
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(LiteDlApp(controller: controller));
    await tester.pumpAndSettle();

    final topBefore = tester.getRect(find.byKey(const Key('openNewTaskBtn')));
    final navBefore = tester.getRect(find.text('嗅探'));

    // 进入 immersiveSticky：padding 由 24 归零，viewPadding 保持真实遮挡高度
    tester.view.padding = FakeViewPadding.zero;
    await tester.pump();

    // 列表页整体位置必须不变，否则返回列表时会出现"抖动"
    expect(tester.getRect(find.byKey(const Key('openNewTaskBtn'))), topBefore);
    expect(tester.getRect(find.text('嗅探')), navBefore);
  });
}
