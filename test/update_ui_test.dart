import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/gateway/update_gateway.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/settings/settings_page.dart';
import 'package:litedl/features/settings/update_controller.dart';
import 'package:litedl/features/settings/update_prompt_host.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

class _WidgetUpdateGateway implements UpdateGateway {
  List<String> abis = const ['arm64-v8a', 'armeabi-v7a'];
  String cacheDir = '';
  bool installPermission = true;
  final List<String> notifications = <String>[];
  final List<String> installedPaths = <String>[];

  @override
  Future<AppVersionInfo> getCurrentVersion() async =>
      const AppVersionInfo(versionName: '1.0.1', versionCode: 2);

  @override
  Future<List<String>> getSupportedAbis() async => abis;

  @override
  Future<String> getUpdateCacheDir() async => cacheDir;

  @override
  Future<bool> hasInstallPermission() async => installPermission;

  @override
  Future<void> openUnknownSourcesSettings() async {}

  @override
  Future<bool> verifySha256(String path, String expectedSha256) async => true;

  @override
  Future<InstallStartResult> installApk(String path) async {
    installedPaths.add(path);
    return InstallStartResult.started;
  }

  @override
  Future<void> notifyUpdateAvailable({
    required String versionName,
    required String text,
  }) async {
    notifications.add('$versionName|$text');
  }
}

String _manifestBody({int versionCode = 3, String versionName = '1.0.2'}) {
  return jsonEncode({
    'versionName': versionName,
    'versionCode': versionCode,
    'changelog': '## 新增功能\n- 支持应用内更新',
    'apks': {
      'arm64-v8a': {
        'url': 'https://example.org/LiteDL-v$versionName-arm64-v8a.apk',
        'sha256': 'abc123',
        'size': 9,
      },
    },
  });
}

class _Env {
  _Env(this.downloads, this.update, this.gateway, this.tempDir);

  final DownloadsController downloads;
  final UpdateController update;
  final _WidgetUpdateGateway gateway;
  final Directory tempDir;

  void dispose() {
    update.dispose();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  }
}

Future<_Env> _createEnv({
  String? body,
  bool downloadThrows = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppSettingsStore.create();
  final downloads = DownloadsController(
    gateway: FakeDownloadEngineGateway(),
    settingsStore: store,
  );
  await downloads.init();
  final tempDir = Directory.systemTemp.createTempSync('litedl_update_ui_');
  final gateway = _WidgetUpdateGateway()..cacheDir = tempDir.path;
  final update = UpdateController(
    gateway: gateway,
    settingsStore: store,
    manifestUrl: 'https://example.org/update.json',
    fetchManifest: (_) async => body ?? _manifestBody(),
    downloadApk: (uri, target, onProgress) async {
      if (downloadThrows) throw const SocketException('offline');
      final bytes = utf8.encode('apk-bytes');
      target.writeAsBytesSync(bytes);
      onProgress(bytes.length, bytes.length);
    },
  );
  await update.init(startPolling: false);
  return _Env(downloads, update, gateway, tempDir);
}

Widget _hostApp(_Env env, GlobalKey<NavigatorState> navKey) {
  return MaterialApp(
    navigatorKey: navKey,
    theme: buildAppTheme(Brightness.light),
    builder: (context, child) => UpdatePromptHost(
      controller: env.update,
      navigatorKey: navKey,
      child: child ?? const SizedBox.shrink(),
    ),
    home: const Scaffold(body: SizedBox.shrink()),
  );
}

void main() {
  testWidgets('设置页展示当前版本，手动检查已是最新时给出提示', (tester) async {
    final env = await _createEnv(
      body: _manifestBody(versionCode: 2, versionName: '1.0.1'),
    );
    addTearDown(env.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: SettingsPage(
            controller: env.downloads,
            updateController: env.update,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settingsPanelUpdate')), findsOneWidget);
    expect(find.text('v1.0.1 (2)'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('summaryUpdate'))).data,
      'v1.0.1',
    );

    await tester.ensureVisible(find.byKey(const Key('updateCheckBtn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('updateCheckBtn')));
    await tester.pumpAndSettle();

    expect(find.text('当前已是最新版本'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('summaryUpdate'))).data,
      '已是最新',
    );
  });

  testWidgets('发现新版本自动弹窗，立即升级下载完成后可安装', (tester) async {
    final env = await _createEnv();
    addTearDown(env.dispose);
    final navKey = GlobalKey<NavigatorState>();

    await tester.pumpWidget(_hostApp(env, navKey));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('updateDialog')), findsOneWidget);
    expect(find.text('发现新版本 v1.0.2'), findsOneWidget);
    expect(find.byKey(const Key('updateChangelog')), findsOneWidget);
    expect(env.gateway.notifications, ['1.0.2|新增功能']);

    await tester.tap(find.byKey(const Key('updateUpgradeBtn')));
    await tester.pumpAndSettle();

    expect(env.update.phase, UpdatePhase.readyToInstall);
    expect(find.byKey(const Key('updateInstallBtn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('updateInstallBtn')));
    await tester.pumpAndSettle();

    expect(env.gateway.installedPaths, [env.update.apkPath]);
    expect(find.byKey(const Key('updateDialog')), findsNothing);
  });

  testWidgets('忽略此版本：关闭弹窗、持久化跳过版本并更新摘要', (tester) async {
    final env = await _createEnv();
    addTearDown(env.dispose);
    final navKey = GlobalKey<NavigatorState>();

    await tester.pumpWidget(_hostApp(env, navKey));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('updateDialog')), findsOneWidget);

    await tester.tap(find.byKey(const Key('updateSkipBtn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('updateDialog')), findsNothing);
    expect(env.update.isSkipped, isTrue);
    expect(env.update.panelSummary, '已忽略 v1.0.2');
    final store = await AppSettingsStore.create();
    expect(store.loadSkippedUpdateVersion(), 3);
  });

  testWidgets('下载失败时弹窗展示错误提示与重试按钮', (tester) async {
    final env = await _createEnv(downloadThrows: true);
    addTearDown(env.dispose);
    final navKey = GlobalKey<NavigatorState>();

    await tester.pumpWidget(_hostApp(env, navKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('updateUpgradeBtn')));
    await tester.pumpAndSettle();

    expect(env.update.phase, UpdatePhase.failed);
    expect(find.byKey(const Key('updateErrorText')), findsOneWidget);
    expect(find.text('网络不可用，请检查网络后重试'), findsOneWidget);
    expect(find.byKey(const Key('updateRetryBtn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('updateCloseBtn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('updateDialog')), findsNothing);
  });
}
