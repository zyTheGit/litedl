import 'package:flutter/material.dart';
import 'package:litedl/app.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await AppSettingsStore.create();
  final gateway = MethodChannelDownloadEngineGateway();
  final controller = DownloadsController(
    gateway: gateway,
    settingsStore: store,
  );
  await controller.init();
  runApp(LiteDlApp(controller: controller));
}
