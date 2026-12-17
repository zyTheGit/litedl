import 'dart:async';
import 'dart:io';

import 'package:litedl/core/gateway/update_gateway.dart';
import 'package:litedl/core/gateway/update_http_client.dart';
import 'package:litedl/core/models/update_manifest.dart';

/// 安装包下载与完整性校验：复用已校验通过的缓存包，失败时清理残留文件。
class UpdateApkDownloader {
  UpdateApkDownloader({
    required this.gateway,
    required this.downloadApk,
  });

  final UpdateGateway gateway;
  final ApkFileDownloader downloadApk;

  Future<File> ensureDownloaded({
    required UpdateManifest manifest,
    required UpdateApkAsset asset,
    required String? abi,
    required void Function(int received, int total) onProgress,
  }) async {
    if (asset.sha256.isEmpty) throw const FormatException('安装包缺少校验值');
    final target = await _targetFile(manifest, abi);
    if (target.existsSync() &&
        await gateway.verifySha256(target.path, asset.sha256)) {
      return target;
    }
    if (target.existsSync()) target.deleteSync();
    try {
      await downloadApk(Uri.parse(asset.url), target, onProgress);
      if (!await gateway.verifySha256(target.path, asset.sha256)) {
        throw const FormatException('安装包校验失败，请重试');
      }
      return target;
    } catch (_) {
      if (target.existsSync()) UpdateHttpClient.runCatchingDelete(target);
      rethrow;
    }
  }

  Future<File> _targetFile(UpdateManifest manifest, String? abi) async {
    final dirPath = await gateway.getUpdateCacheDir();
    if (dirPath.isEmpty) throw StateError('无法获取更新缓存目录');
    final dir = Directory(dirPath);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final safeVersion =
        manifest.versionName.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    return File('${dir.path}/LiteDL-$safeVersion-${abi ?? 'unknown'}.apk');
  }
}

/// 把更新流程中的异常转成用户可读提示。
String describeUpdateError(Object error, {required String fallback}) {
  if (error is TimeoutException) return '连接超时，请检查网络后重试';
  if (error is SocketException) return '网络不可用，请检查网络后重试';
  if (error is HttpException) {
    return error.message.isEmpty ? fallback : error.message;
  }
  if (error is FormatException) {
    return error.message.isEmpty ? fallback : error.message;
  }
  if (error is StateError) {
    final message = error.message.toString();
    return message.isEmpty ? fallback : message;
  }
  return fallback;
}
