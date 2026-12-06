import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/app.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/models/proxy_config.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/settings/settings_page.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<DownloadsController> createController() async {
    final store = await AppSettingsStore.create();
    final gateway = FakeDownloadEngineGateway();
    final controller = DownloadsController(
      gateway: gateway,
      settingsStore: store,
    );
    await controller.init();
    return controller;
  }

  testWidgets('四大板块与顶部定位条在浅色/深色主题下正常渲染且摘要联动更新', (tester) async {
    final controller = await createController();

    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(brightness),
          home: Scaffold(body: SettingsPage(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('settingsAnchorBar')), findsOneWidget);
      expect(find.byKey(const Key('settingsPanelDownload')), findsOneWidget);
      expect(find.byKey(const Key('settingsPanelSniff')), findsOneWidget);
      expect(find.byKey(const Key('settingsPanelNetwork')), findsOneWidget);
      expect(find.byKey(const Key('settingsPanelSystem')), findsOneWidget);

      expect(
        tester.widget<Text>(find.byKey(const Key('summaryDownload'))).data,
        '8 线程 · MP4',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('summarySniff'))).data,
        '已启用 3 条规则',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('summaryNetwork'))).data,
        '直连 · 仅 Wi-Fi',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('summarySystem'))).data,
        '跟随系统',
      );
    }

    await controller.updateConfig(
      controller.config.copyWith(
        maxThreads: 16,
        defaultFormat: TargetFormat.mkv,
        wifiOnly: false,
      ),
    );
    await controller.addFilterRule(isBlacklist: true, keyword: 'promo');
    await controller.updateProxyConfig(
      const ProxyConfig(mode: ProxyMode.socks5, host: '127.0.0.1', port: 1080),
    );
    await controller.setThemeMode(ThemeMode.dark);
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('summaryDownload'))).data,
      '16 线程 · MKV',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('summarySniff'))).data,
      '已启用 4 条规则',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('summaryNetwork'))).data,
      'SOCKS5',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('summarySystem'))).data,
      '深色',
    );
  });

  testWidgets('点击顶部定位条滚动到对应板块并切换高亮状态', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = await createController();
    await tester.pumpWidget(LiteDlApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    bool isAnchorSelected(String name) {
      final sem = tester.getSemantics(find.byKey(Key('settingsAnchor_$name')));
      return sem.flagsCollection.isSelected == Tristate.isTrue;
    }

    expect(isAnchorSelected('download'), isTrue);
    expect(isAnchorSelected('network'), isFalse);

    await tester.tap(find.byKey(const Key('settingsAnchor_network')));
    await tester.pumpAndSettle();

    expect(isAnchorSelected('network'), isTrue);
    expect(isAnchorSelected('download'), isFalse);

    await tester.tap(find.byKey(const Key('settingsAnchor_system')));
    await tester.pumpAndSettle();

    expect(isAnchorSelected('system'), isTrue);
    expect(find.text('界面外观主题'), findsOneWidget);
  });

  testWidgets('手动滚动到底部时自动高亮系统板块', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = await createController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(body: SettingsPage(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    final scrollFinder = find.byType(SingleChildScrollView);
    await tester.fling(scrollFinder, const Offset(0, -1800), 2000);
    await tester.pumpAndSettle();

    final sem = tester.getSemantics(
      find.byKey(const Key('settingsAnchor_system')),
    );
    expect(sem.flagsCollection.isSelected, Tristate.isTrue);
  });
}
