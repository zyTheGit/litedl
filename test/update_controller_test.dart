import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/gateway/update_gateway.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/settings/update_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeUpdateGateway implements UpdateGateway {
  AppVersionInfo version =
      const AppVersionInfo(versionName: '1.0.1', versionCode: 2);
  List<String> abis = const ['arm64-v8a', 'armeabi-v7a'];
  String cacheDir = '';
  bool installPermission = true;
  bool verifyResult = true;
  final List<String> notifications = <String>[];
  final List<String> verified = <String>[];
  final List<String> installedPaths = <String>[];
  int openedSettingsCount = 0;

  @override
  Future<AppVersionInfo> getCurrentVersion() async => version;

  @override
  Future<List<String>> getSupportedAbis() async => abis;

  @override
  Future<String> getUpdateCacheDir() async => cacheDir;

  @override
  Future<bool> hasInstallPermission() async => installPermission;

  @override
  Future<void> openUnknownSourcesSettings() async {
    openedSettingsCount++;
  }

  @override
  Future<bool> verifySha256(String path, String expectedSha256) async {
    verified.add('$path|$expectedSha256');
    return verifyResult;
  }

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

String _manifestBody({
  String versionName = '1.0.2',
  int versionCode = 3,
  String changelog = '## 新增功能\n- 支持应用内更新',
  String sha256 = 'abc123',
}) {
  return jsonEncode({
    'versionName': versionName,
    'versionCode': versionCode,
    'changelog': changelog,
    'apks': {
      'arm64-v8a': {
        'url': 'https://example.org/LiteDL-v$versionName-arm64-v8a.apk',
        'sha256': sha256,
        'size': 9,
      },
      'armeabi-v7a': {
        'url': 'https://example.org/LiteDL-v$versionName-armeabi-v7a.apk',
        'sha256': sha256,
        'size': 9,
      },
    },
  });
}

class _Harness {
  _Harness(this.controller, this.gateway, this.tempDir);

  final UpdateController controller;
  final _FakeUpdateGateway gateway;
  final Directory tempDir;
  DateTime now = DateTime(2026, 12, 17, 10);
  String body = _manifestBody();
  Object? fetchError;
  bool downloadThrows = false;
  int fetchCalls = 0;
  int downloadCalls = 0;
  String? downloadedUrl;

  void dispose() {
    controller.dispose();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  }
}

Future<_Harness> _createHarness({
  Map<String, Object> prefs = const {},
  List<String> abis = const ['arm64-v8a', 'armeabi-v7a'],
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final store = await AppSettingsStore.create();
  final tempDir = Directory.systemTemp.createTempSync('litedl_update_test_');
  final gateway = _FakeUpdateGateway()
    ..cacheDir = tempDir.path
    ..abis = abis;
  late final _Harness harness;
  final controller = UpdateController(
    gateway: gateway,
    settingsStore: store,
    manifestUrl: 'https://example.org/update.json',
    now: () => harness.now,
    fetchManifest: (uri) async {
      harness.fetchCalls++;
      final error = harness.fetchError;
      if (error != null) throw error;
      return harness.body;
    },
    downloadApk: (uri, target, onProgress) async {
      harness.downloadCalls++;
      harness.downloadedUrl = uri.toString();
      if (harness.downloadThrows) throw const SocketException('offline');
      final bytes = utf8.encode('apk-bytes');
      target.writeAsBytesSync(bytes);
      onProgress(bytes.length, bytes.length);
    },
  );
  harness = _Harness(controller, gateway, tempDir);
  await controller.init();
  return harness;
}

void main() {
  late _Harness h;

  setUp(() async {
    h = await _createHarness();
  });

  tearDown(() {
    h.dispose();
  });

  group('检查更新', () {
    test('发现更高 versionCode：进入 available、发本地通知并请求弹窗', () async {
      final ok = await h.controller.checkForUpdate();
      expect(ok, isTrue);
      expect(h.controller.phase, UpdatePhase.available);
      expect(h.controller.manifest!.versionName, '1.0.2');
      expect(h.controller.dialogRequestSeq, 1);
      expect(h.gateway.notifications, ['1.0.2|新增功能']);
      expect(h.controller.panelSummary, '发现 v1.0.2');
    });

    test('清单带 +4000 兼容偏移（4005）时，v1.0.3 客户端识别到 v1.0.4', () async {
      h.gateway.version =
          const AppVersionInfo(versionName: '1.0.3', versionCode: 4);
      h.body = _manifestBody(versionCode: 4005, versionName: '1.0.4');
      final ok = await h.controller.checkForUpdate();
      expect(ok, isTrue);
      expect(h.controller.phase, UpdatePhase.available);
      expect(h.controller.manifest!.versionCode, 5);
      expect(h.controller.manifest!.versionName, '1.0.4');
      expect(h.gateway.notifications, ['1.0.4|新增功能']);
    });

    test('versionCode 不高于当前版本：进入 upToDate 且不提醒', () async {
      h.body = _manifestBody(versionCode: 2, versionName: '1.0.1');
      final ok = await h.controller.checkForUpdate();
      expect(ok, isTrue);
      expect(h.controller.phase, UpdatePhase.upToDate);
      expect(h.controller.dialogRequestSeq, 0);
      expect(h.gateway.notifications, isEmpty);
      expect(h.controller.panelSummary, '已是最新');
    });

    test('自动检查忽略已跳过的版本，手动检查仍提示且同一版本不重复通知', () async {
      await h.controller.checkForUpdate();
      await h.controller.skipThisVersion();
      expect(h.controller.isSkipped, isTrue);
      expect(h.controller.panelSummary, '已忽略 v1.0.2');

      await h.controller.checkForUpdate();
      expect(h.controller.dialogRequestSeq, 1);
      expect(h.gateway.notifications.length, 1);

      await h.controller.checkForUpdate(manual: true);
      expect(h.controller.dialogRequestSeq, 2);
      expect(h.gateway.notifications.length, 1);

      final store = await AppSettingsStore.create();
      expect(store.loadSkippedUpdateVersion(), 3);
    });

    test('handleAppResumed 按节流间隔轮询，超过间隔后再次检查', () async {
      h.body = _manifestBody(versionCode: 2, versionName: '1.0.1');
      await h.controller.handleAppResumed();
      expect(h.fetchCalls, 1);

      h.now = h.now.add(const Duration(minutes: 5));
      await h.controller.handleAppResumed();
      expect(h.fetchCalls, 1);

      h.now = h.now.add(const Duration(minutes: 40));
      await h.controller.handleAppResumed();
      expect(h.fetchCalls, 2);
    });

    test('关闭自动检查后不随前台恢复轮询，且设置持久化', () async {
      await h.controller.setAutoCheck(false);
      final store = await AppSettingsStore.create();
      expect(store.loadAutoUpdateCheck(), isFalse);

      await h.controller.handleAppResumed();
      expect(h.fetchCalls, 0);

      await h.controller.setAutoCheck(true);
      await Future<void>.delayed(Duration.zero);
      expect(h.fetchCalls, 1);
    });

    test('自动检查失败保持静默；手动检查失败给出提示并可重试', () async {
      h.fetchError = const SocketException('offline');
      final autoOk = await h.controller.checkForUpdate();
      expect(autoOk, isFalse);
      expect(h.controller.phase, UpdatePhase.idle);
      expect(h.controller.dialogRequestSeq, 0);

      final manualOk = await h.controller.checkForUpdate(manual: true);
      expect(manualOk, isFalse);
      expect(h.controller.phase, UpdatePhase.failed);
      expect(h.controller.errorMessage, '网络不可用，请检查网络后重试');
      expect(h.controller.panelSummary, '检查失败');

      h.fetchError = null;
      await h.controller.retry();
      expect(h.controller.phase, UpdatePhase.available);
    });

    test('启动时读取已保存的自动检查开关', () async {
      final disabled = await _createHarness(prefs: {'cfg_auto_update_check': false});
      addTearDown(disabled.dispose);
      expect(disabled.controller.autoCheck, isFalse);
      await disabled.controller.handleAppResumed();
      expect(disabled.fetchCalls, 0);
    });
  });

  group('下载与安装', () {
    test('下载成功并校验通过：进入 readyToInstall 并选对 ABI 包', () async {
      await h.controller.checkForUpdate();
      await h.controller.startDownload();

      expect(h.controller.phase, UpdatePhase.readyToInstall);
      expect(h.controller.apkPath, isNotNull);
      expect(File(h.controller.apkPath!).existsSync(), isTrue);
      expect(h.controller.apkPath!.endsWith('LiteDL-1.0.2-arm64-v8a.apk'), isTrue);
      expect(
        h.downloadedUrl,
        'https://example.org/LiteDL-v1.0.2-arm64-v8a.apk',
      );
      expect(h.gateway.verified, ['${h.controller.apkPath}|abc123']);
      expect(h.controller.downloadProgress, 1.0);
      expect(h.controller.panelSummary, '待安装');
    });

    test('校验失败：进入 failed 并删除残留安装包', () async {
      h.gateway.verifyResult = false;
      await h.controller.checkForUpdate();
      await h.controller.startDownload();

      expect(h.controller.phase, UpdatePhase.failed);
      expect(h.controller.errorMessage, contains('校验'));
      expect(h.controller.panelSummary, '下载失败');
      expect(
        h.tempDir.listSync().whereType<File>().where(
              (f) => f.path.endsWith('.apk') || f.path.endsWith('.part'),
            ),
        isEmpty,
      );
    });

    test('已下载且校验通过的缓存包直接复用，不重复下载', () async {
      await h.controller.checkForUpdate();
      await h.controller.startDownload();
      await h.controller.startDownload();

      expect(h.downloadCalls, 1);
      expect(h.controller.phase, UpdatePhase.readyToInstall);
    });

    test('下载异常给出中文提示，重试后成功', () async {
      await h.controller.checkForUpdate();
      h.downloadThrows = true;
      await h.controller.startDownload();
      expect(h.controller.phase, UpdatePhase.failed);
      expect(h.controller.errorMessage, '网络不可用，请检查网络后重试');

      h.downloadThrows = false;
      await h.controller.retry();
      expect(h.controller.phase, UpdatePhase.readyToInstall);
    });

    test('设备 ABI 无匹配安装包：直接失败并提示', () async {
      final noAbi = await _createHarness(abis: const ['x86']);
      addTearDown(noAbi.dispose);
      await noAbi.controller.checkForUpdate();
      await noAbi.controller.startDownload();
      expect(noAbi.controller.phase, UpdatePhase.failed);
      expect(noAbi.controller.errorMessage, contains('暂无匹配安装包'));
      expect(noAbi.downloadCalls, 0);
    });

    test('缺少 sha256 的清单项拒绝下载', () async {
      h.body = _manifestBody(sha256: '');
      await h.controller.checkForUpdate();
      await h.controller.startDownload();
      expect(h.controller.phase, UpdatePhase.failed);
      expect(h.controller.errorMessage, '安装包缺少校验值');
      expect(h.downloadCalls, 0);
    });

    test('有安装权限：直接调起系统安装器', () async {
      await h.controller.checkForUpdate();
      await h.controller.startDownload();
      final ok = await h.controller.install();

      expect(ok, isTrue);
      expect(h.gateway.installedPaths, [h.controller.apkPath]);
      expect(h.gateway.openedSettingsCount, 0);
    });

    test('无安装权限：打开未知来源设置，授权返回后自动续接安装', () async {
      h.gateway.installPermission = false;
      await h.controller.checkForUpdate();
      await h.controller.startDownload();
      final ok = await h.controller.install();

      expect(ok, isTrue);
      expect(h.gateway.installedPaths, isEmpty);
      expect(h.gateway.openedSettingsCount, 1);

      h.gateway.installPermission = true;
      await h.controller.handleAppResumed();
      expect(h.gateway.installedPaths, [h.controller.apkPath]);
    });
  });
}
