import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/app.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/features/player/video_player_page.dart';
import 'package:litedl/features/settings/app_lock_gate.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/screen_orientation_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';
import 'player_page_test.dart';

Future<DownloadsController> _boot(
  FakeDownloadEngineGateway gateway, {
  bool appLockEnabled = false,
}) async {
  final store = await AppSettingsStore.create();
  if (appLockEnabled) await store.saveAppLock(true);
  final controller = DownloadsController(
    gateway: gateway,
    settingsStore: store,
    proxyApplier: (_) async {},
  );
  await controller.init();
  return controller;
}

void _enterBackground(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void _returnToForeground(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ScreenOrientationHelper.resetTestHooks();
  });

  tearDown(ScreenOrientationHelper.resetTestHooks);

  test('开启应用锁需通过系统验证并持久化', () async {
    final gateway = FakeDownloadEngineGateway()..authResult = true;
    final controller = await _boot(gateway);
    expect(controller.appLockEnabled, isFalse);

    final result = await controller.setAppLockEnabled(true);

    expect(result, AppLockToggleResult.updated);
    expect(controller.appLockEnabled, isTrue);
    expect(gateway.authCalls, 1);
    expect(gateway.lastSecureScreen, isTrue);

    final reloaded = await AppSettingsStore.create();
    expect(reloaded.loadAppLock(), isTrue);
  });

  test('取消验证时开关保持关闭', () async {
    final gateway = FakeDownloadEngineGateway()..authResult = false;
    final controller = await _boot(gateway);

    final result = await controller.setAppLockEnabled(true);

    expect(result, AppLockToggleResult.cancelled);
    expect(controller.appLockEnabled, isFalse);
  });

  test('设备未设置锁屏/指纹时拒绝开启且不拉起验证', () async {
    final gateway = FakeDownloadEngineGateway()..appLockCapability = 'NONE';
    final controller = await _boot(gateway);

    final result = await controller.setAppLockEnabled(true);

    expect(result, AppLockToggleResult.unavailable);
    expect(controller.appLockEnabled, isFalse);
    expect(gateway.authCalls, 0);
  });

  test('关闭应用锁不触发验证', () async {
    final gateway = FakeDownloadEngineGateway()..authResult = true;
    final controller = await _boot(gateway, appLockEnabled: true);

    final result = await controller.setAppLockEnabled(false);

    expect(result, AppLockToggleResult.updated);
    expect(controller.appLockEnabled, isFalse);
    expect(gateway.authCalls, 0);
  });

  testWidgets('开启应用锁后冷启动先显示锁屏，验证通过才进入主界面', (tester) async {
    final gateway = FakeDownloadEngineGateway()..authResult = false;
    final controller = await _boot(gateway, appLockEnabled: true);

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: AppLockGate(
        controller: controller,
        child: const Scaffold(body: Text('主界面')),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('appLockScreen')), findsOneWidget);
    expect(gateway.authCalls, 1);

    gateway.authResult = true;
    await tester.tap(find.byKey(const Key('appLockUnlockBtn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('appLockScreen')), findsNothing);
    expect(find.text('主界面'), findsOneWidget);
  });

  testWidgets('退到后台再返回需要重新验证', (tester) async {
    final gateway = FakeDownloadEngineGateway()..authResult = true;
    final controller = await _boot(gateway, appLockEnabled: true);

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: AppLockGate(
        controller: controller,
        child: const Scaffold(body: Text('主界面')),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('主界面'), findsOneWidget);

    _enterBackground(tester);
    await tester.pumpAndSettle();

    // 后台期间不渲染帧，回到前台时应先看到锁屏并要求重新验证。
    gateway.authResult = false;
    _returnToForeground(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('appLockScreen')), findsOneWidget);

    gateway.authResult = true;
    await tester.tap(find.byKey(const Key('appLockUnlockBtn')));
    await tester.pumpAndSettle();
    expect(find.text('主界面'), findsOneWidget);
  });

  testWidgets('锁屏期间系统验证未挂起再次回到前台时不重复上锁', (tester) async {
    final gateway = FakeDownloadEngineGateway()..authResult = false;
    final controller = await _boot(gateway, appLockEnabled: true);

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: AppLockGate(
        controller: controller,
        child: const Scaffold(body: Text('主界面')),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('appLockScreen')), findsOneWidget);

    // 系统验证弹层本身会触发前后台切换，或用户取消后回到前台，不应自动重复拉起验证。
    final before = gateway.authCalls;
    _enterBackground(tester);
    _returnToForeground(tester);
    await tester.pumpAndSettle();
    expect(gateway.authCalls, before);
    expect(find.byKey(const Key('appLockScreen')), findsOneWidget);
  });

  testWidgets('关闭应用锁后立即显示主界面', (tester) async {
    final gateway = FakeDownloadEngineGateway()..authResult = false;
    final controller = await _boot(gateway, appLockEnabled: true);

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: AppLockGate(
        controller: controller,
        child: const Scaffold(body: Text('主界面')),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('appLockScreen')), findsOneWidget);

    gateway.authResult = true;
    controller.setAppLockEnabled(false);
    await tester.pumpAndSettle();
    expect(find.text('主界面'), findsOneWidget);
  });

  test('ScreenOrientationHelper 锁屏覆盖期间锁定竖屏，解锁后恢复横屏沉浸态', () async {
    final orientations = <List<DeviceOrientation>>[];
    final modes = <SystemUiMode>[];
    ScreenOrientationHelper.orientationsSetter = (o) async => orientations.add(o);
    ScreenOrientationHelper.systemUiModeSetter = (m) async => modes.add(m);

    await ScreenOrientationHelper.enterImmersive();
    await ScreenOrientationHelper.setLandscape(true);
    expect(ScreenOrientationHelper.hasLandscapeContent, isTrue);

    await ScreenOrientationHelper.enterLockPortraitOverride();
    expect(orientations.last, const [DeviceOrientation.portraitUp]);
    expect(modes.last, SystemUiMode.edgeToEdge);

    // 锁屏覆盖期间底层横屏调用不得破坏竖屏锁定
    await ScreenOrientationHelper.setLandscape(true);
    expect(orientations.last, const [DeviceOrientation.portraitUp]);

    await ScreenOrientationHelper.exitLockPortraitOverride();
    expect(orientations.last, const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    expect(modes.last, SystemUiMode.immersiveSticky);
  });

  testWidgets('横屏内置播放器跳转外部播放器前先暂停，返回后先切竖屏上锁且解锁后恢复横屏',
      (tester) async {
    final orientations = <List<DeviceOrientation>>[];
    final modes = <SystemUiMode>[];
    ScreenOrientationHelper.orientationsSetter = (o) async => orientations.add(o);
    ScreenOrientationHelper.systemUiModeSetter = (m) async => modes.add(m);

    final player = FakePreviewPlayer(
      initial: const PreviewPlayerValue(
        initialized: true,
        aspectRatio: 16 / 9,
        duration: Duration(minutes: 2),
      ),
    );
    var externalOpened = 0;
    final gateway = FakeDownloadEngineGateway()..authResult = true;
    final controller = await _boot(gateway, appLockEnabled: true);

    await tester.pumpWidget(LiteDlApp(controller: controller));
    await tester.pumpAndSettle();

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerPage(
          source: '/data/video.mp4',
          autoLandscape: true,
          previewBuilder: (_, {headers = const {}}) => player,
          onOpenExternal: () async {
            externalOpened++;
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(orientations.last, const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    // 点击外部打开前先暂停内置播放
    await tester.tap(find.byTooltip('外部打开'), warnIfMissed: false);
    final openBtn = tester.widget<IconButton>(
      find.ancestor(of: find.byTooltip('外部打开'), matching: find.byType(IconButton)).first,
    );
    openBtn.onPressed?.call();
    await tester.pump();
    expect(externalOpened, greaterThanOrEqualTo(1));
    expect(player.calls.last, 'pause');

    // 切后台再返回前台：AppLockGate 在 MaterialApp.builder 下遮住二级路由并切回竖屏
    gateway.authResult = false;
    _enterBackground(tester);
    await tester.pump();
    expect(orientations.last, const [DeviceOrientation.portraitUp]);
    expect(modes.last, SystemUiMode.edgeToEdge);

    _returnToForeground(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('appLockScreen')), findsOneWidget);

    // 验证通过后恢复播放器横屏沉浸态
    gateway.authResult = true;
    await tester.tap(find.byKey(const Key('appLockUnlockBtn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('appLockScreen')), findsNothing);
    expect(orientations.last, const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    expect(modes.last, SystemUiMode.immersiveSticky);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
