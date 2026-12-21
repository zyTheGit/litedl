import 'package:flutter/material.dart';
import 'package:litedl/app.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/gateway/update_gateway.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/player/quality_selector.dart';
import 'package:litedl/features/settings/update_controller.dart';
import 'package:litedl/shared/utils/screen_orientation_helper.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ScreenOrientationHelper.restorePortrait();
  final store = await AppSettingsStore.create();
  // 冷启动回填手动锁定的画质，避免预览重新进入后退回"自动"。
  await PlayerQualityPinStore.attach(store.rawPrefs);
  final gateway = MethodChannelDownloadEngineGateway();
  final controller = DownloadsController(
    gateway: gateway,
    settingsStore: store,
  );
  await controller.init();
  final updateController = UpdateController(
    gateway: MethodChannelUpdateGateway(),
    settingsStore: store,
  );
  await updateController.init();
  runApp(
    LiteDlApp(
      controller: controller,
      updateController: updateController,
    ),
  );
}
