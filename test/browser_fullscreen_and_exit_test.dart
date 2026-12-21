import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/app.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/browser_back_policy.dart';
import 'package:litedl/features/browser/browser_fullscreen_controller.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/player/player_device_controls.dart';
import 'package:litedl/shared/utils/screen_orientation_helper.dart';
import 'package:litedl/shared/widgets/app_toggle.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

void main() {
  group('BrowserFullscreenController & resolveBrowserBackIntent', () {
    final orientationsLog = <List<DeviceOrientation>>[];
    final uiModesLog = <SystemUiMode>[];
    final keepScreenOnLog = <bool>[];

    setUp(() {
      orientationsLog.clear();
      uiModesLog.clear();
      keepScreenOnLog.clear();
      ScreenOrientationHelper.orientationsSetter = (list) async {
        orientationsLog.add(list);
      };
      ScreenOrientationHelper.systemUiModeSetter = (mode) async {
        uiModesLog.add(mode);
      };
    });

    tearDown(ScreenOrientationHelper.resetTestHooks);

    test('resolveBrowserBackIntent 在嗅探 Tab 全屏时优先退出全屏', () {
      expect(
        resolveBrowserBackIntent(
          tabActive: true,
          canGoBack: true,
          inFullscreen: true,
        ),
        BrowserBackIntent.exitFullscreen,
      );
      expect(
        resolveBrowserBackIntent(
          tabActive: false,
          canGoBack: true,
          inFullscreen: true,
        ),
        BrowserBackIntent.exitApp,
      );
    });

    test('进入与退出网页全屏联动屏幕方向、沉浸栏与常亮', () async {
      const channel = MethodChannel('com.litedl.app/player');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'setKeepScreenOn') {
          keepScreenOnLog.add((call.arguments as Map)['enabled'] == true);
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final device = PlayerDeviceControls(channel: channel);
      final fs = BrowserFullscreenController(device: device);

      await fs.enter(null);
      expect(fs.isFullscreen, isTrue);
      expect(keepScreenOnLog, [true]);
      expect(uiModesLog, [SystemUiMode.immersiveSticky]);
      expect(orientationsLog.last, [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);

      await fs.exitViaBack(null);
      expect(fs.isFullscreen, isFalse);
      expect(keepScreenOnLog, [true, false]);
      expect(uiModesLog.last, SystemUiMode.edgeToEdge);
      expect(orientationsLog.last, [DeviceOrientation.portraitUp]);
    });
  });

  group('退出 App 前浏览数据清理提示', () {
    Future<DownloadsController> bootController({
      FakeDownloadEngineGateway? gateway,
    }) async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppSettingsStore.create();
      final controller = DownloadsController(
        gateway: gateway ?? FakeDownloadEngineGateway(),
        settingsStore: store,
      );
      await controller.init();
      return controller;
    }

    Future<void> triggerSystemBack(WidgetTester tester) async {
      final dynamic widgetsAppState = tester.state(find.byType(WidgetsApp));
      await widgetsAppState.didPopRoute();
      await tester.pumpAndSettle();
    }

    testWidgets('无历史无缓存时根 PopScope 直接放行退出，不弹清理提示', (tester) async {
      final controller = await bootController();
      var exited = 0;

      await tester.pumpWidget(
        LiteDlApp(
          controller: controller,
          onExitApp: () async => exited++,
        ),
      );
      await tester.pumpAndSettle();

      final popScope = tester.widget<PopScope<dynamic>>(
        find.byWidgetPredicate((w) => w is PopScope, skipOffstage: false),
      );
      expect(popScope.canPop, isTrue);

      await triggerSystemBack(tester);
      expect(find.text('退出前清理浏览数据？'), findsNothing);
      expect(exited, 0);
    });

    testWidgets('存在历史或缓存时弹窗，取消不退出，清理并退出清除全部', (tester) async {
      final gateway = FakeDownloadEngineGateway()
        ..browserCacheBytes = 2 * 1024 * 1024;
      final controller = await bootController(gateway: gateway);
      controller.browserHistory.record('https://example.com/watch/1', title: '剧集 1');
      var exited = 0;
      var clearedCache = 0;
      var clearedCookies = 0;

      await tester.pumpWidget(
        LiteDlApp(
          controller: controller,
          onExitApp: () async => exited++,
          onClearBrowserCache: () async {
            clearedCache++;
            gateway.browserCacheBytes = 0;
          },
          onClearBrowserCookies: () async => clearedCookies++,
        ),
      );
      await tester.pumpAndSettle();

      await triggerSystemBack(tester);
      expect(find.text('退出前清理浏览数据？'), findsOneWidget);
      expect(find.textContaining('1 条嗅探浏览记录'), findsOneWidget);
      expect(find.textContaining('2.0 MB 网页缓存'), findsOneWidget);

      await tester.tap(find.byKey(const Key('exitCancelBtn')));
      await tester.pumpAndSettle();
      expect(exited, 0);
      expect(controller.confirmExitCleanup, isTrue);

      await triggerSystemBack(tester);
      expect(find.text('退出前清理浏览数据？'), findsOneWidget);
      await tester.tap(find.byKey(const Key('exitClearAndExitBtn')));
      await tester.pumpAndSettle();

      expect(clearedCache, 1);
      expect(clearedCookies, 1);
      expect(controller.browserHistory.isEmpty, isTrue);
      expect(controller.hasBrowserCleanupData, isFalse);
      expect(exited, 1);
    });

    testWidgets('勾选下次不再提示并直接退出后持久化且下次不再弹窗', (tester) async {
      final controller = await bootController();
      controller.browserHistory.record('https://example.com/watch/2', title: '剧集 2');
      var exited = 0;

      await tester.pumpWidget(
        LiteDlApp(
          controller: controller,
          onExitApp: () async => exited++,
        ),
      );
      await tester.pumpAndSettle();

      await triggerSystemBack(tester);
      expect(find.text('退出前清理浏览数据？'), findsOneWidget);

      await tester.tap(find.byKey(const Key('exitDontRemindCheckbox')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('exitDirectBtn')));
      await tester.pumpAndSettle();

      expect(controller.confirmExitCleanup, isFalse);
      expect(controller.settingsStore.loadConfirmExitCleanup(), isFalse);
      expect(exited, 1);
      expect(controller.browserHistory.length, 1);

      // 勾选「下次不再提示」后，根 PopScope 已变为 canPop=true，直接交还系统退出不再拦截弹窗。
      final popScope = tester.widget<PopScope<dynamic>>(
        find.byWidgetPredicate((w) => w is PopScope, skipOffstage: false),
      );
      expect(popScope.canPop, isTrue);
      await triggerSystemBack(tester);
      expect(find.text('退出前清理浏览数据？'), findsNothing);
    });

    testWidgets('设置页可重新开启退出前清理提醒开关', (tester) async {
      final controller = await bootController();
      await controller.setConfirmExitCleanup(false);

      await tester.pumpWidget(LiteDlApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();

      final toggle = find.descendant(
        of: find.byKey(const Key('confirmExitCleanupRow')),
        matching: find.byType(AppToggle),
      );
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(controller.confirmExitCleanup, isTrue);
    });
  });
}
