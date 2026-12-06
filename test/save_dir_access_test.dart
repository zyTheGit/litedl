import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/models/proxy_config.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 只关心目录授权校验：其余接口用 noSuchMethod 兜底。
class _DirGateway implements DownloadEngineGateway {
  _DirGateway({required this.granted});

  final bool granted;
  final List<String> checked = [];
  EngineConfig? lastConfig;

  @override
  Future<bool> hasSaveDirAccess(String saveDirUri) async {
    checked.add(saveDirUri);
    return granted;
  }

  @override
  Future<void> updateConfig(EngineConfig config, {ProxyConfig? proxy}) async {
    lastConfig = config;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

Future<DownloadsController> _boot(_DirGateway gateway) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppSettingsStore.create();
  return DownloadsController(gateway: gateway, settingsStore: store);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('授权失效时回退默认目录并把配置推给引擎', () async {
    final gateway = _DirGateway(granted: false);
    final controller = await _boot(gateway);
    await controller.updateConfig(
      controller.config.copyWith(saveDirUri: 'content://tree/abc'),
    );
    gateway.lastConfig = null;

    await controller.verifySaveDirAccess();

    expect(gateway.checked, ['content://tree/abc']);
    // 空串即「未自定义」，设置页显示系统下载目录，引擎侧也按未配置处理。
    expect(controller.config.saveDirUri, '');
    expect(gateway.lastConfig?.saveDirUri, '');
  });

  test('授权有效时不动用户选择', () async {
    final gateway = _DirGateway(granted: true);
    final controller = await _boot(gateway);
    await controller.updateConfig(
      controller.config.copyWith(saveDirUri: 'content://tree/abc'),
    );
    gateway.lastConfig = null;

    await controller.verifySaveDirAccess();

    expect(controller.config.saveDirUri, 'content://tree/abc');
    expect(gateway.lastConfig, isNull, reason: '未失效不应重推配置');
  });

  test('未配置自定义目录时不发起校验', () async {
    final gateway = _DirGateway(granted: true);
    final controller = await _boot(gateway);

    await controller.verifySaveDirAccess();

    expect(gateway.checked, isEmpty);
  });
}
