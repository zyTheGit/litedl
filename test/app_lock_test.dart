import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/settings/app_lock_gate.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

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
  });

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
}
