import 'package:flutter/services.dart';
import 'package:litedl/core/models/update_manifest.dart';

/// 当前安装包版本信息（来自 Android `PackageManager`）。
class AppVersionInfo {
  const AppVersionInfo({required this.versionName, required this.versionCode});

  static const unknown = AppVersionInfo(versionName: '', versionCode: 0);

  final String versionName;

  /// 基础 versionCode（已剥离 Flutter 分 ABI 构建叠加的 abiVersionCode * 1000 偏移）。
  final int versionCode;

  bool get isKnown => versionCode > 0;
}

enum InstallStartResult {
  started,
  needPermission;

  static InstallStartResult fromWire(String? raw) =>
      raw == 'NEED_PERMISSION' ? needPermission : started;
}

/// 应用更新平台能力网关（Android 原生实现见 `UpdateChannel.kt`）。
abstract class UpdateGateway {
  Future<AppVersionInfo> getCurrentVersion();
  Future<List<String>> getSupportedAbis();
  Future<String> getUpdateCacheDir();
  Future<bool> hasInstallPermission();
  Future<void> openUnknownSourcesSettings();
  Future<bool> verifySha256(String path, String expectedSha256);
  Future<InstallStartResult> installApk(String path);

  /// 发本地通知提醒有新版本（Android 13+ 会顺带申请通知权限）。
  Future<void> notifyUpdateAvailable({
    required String versionName,
    required String text,
  });
}

class MethodChannelUpdateGateway implements UpdateGateway {
  MethodChannelUpdateGateway({MethodChannel? methodChannel})
      : _channel =
            methodChannel ?? const MethodChannel('com.litedl.app/updates');

  final MethodChannel _channel;

  @override
  Future<AppVersionInfo> getCurrentVersion() async {
    try {
      final raw =
          await _channel.invokeMapMethod<String, dynamic>('getCurrentVersion');
      if (raw == null) return AppVersionInfo.unknown;
      final name = raw['versionName'];
      final code = raw['versionCode'];
      return AppVersionInfo(
        versionName: name is String ? name : '',
        versionCode: code is num ? normalizeVersionCode(code.toInt()) : 0,
      );
    } on MissingPluginException {
      return AppVersionInfo.unknown;
    }
  }

  @override
  Future<List<String>> getSupportedAbis() async {
    try {
      final raw = await _channel.invokeListMethod<dynamic>('getSupportedAbis');
      return raw?.whereType<String>().toList(growable: false) ?? const [];
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<String> getUpdateCacheDir() async {
    try {
      return await _channel.invokeMethod<String>('getUpdateCacheDir') ?? '';
    } on MissingPluginException {
      return '';
    }
  }

  @override
  Future<bool> hasInstallPermission() async {
    try {
      return await _channel.invokeMethod<bool>('hasInstallPermission') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> openUnknownSourcesSettings() async {
    try {
      await _channel.invokeMethod<void>('openUnknownSourcesSettings');
    } on MissingPluginException {
      // 非 Android 宿主没有对应的系统设置页。
    }
  }

  @override
  Future<bool> verifySha256(String path, String expectedSha256) async {
    try {
      final ok = await _channel.invokeMethod<bool>('verifySha256', {
        'path': path,
        'sha256': expectedSha256,
      });
      return ok ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<InstallStartResult> installApk(String path) async {
    final raw =
        await _channel.invokeMethod<String>('installApk', {'path': path});
    return InstallStartResult.fromWire(raw);
  }

  @override
  Future<void> notifyUpdateAvailable({
    required String versionName,
    required String text,
  }) async {
    try {
      await _channel.invokeMethod<void>('notifyUpdateAvailable', {
        'versionName': versionName,
        'text': text,
      });
    } on MissingPluginException {
      // 测试/桌面宿主没有本地通知能力。
    }
  }
}
