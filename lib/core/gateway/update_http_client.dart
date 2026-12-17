import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 默认版本清单地址：GitHub Releases 最新正式版里的 `update.json`（由 release.yml 生成上传）。
///
/// 走 `releases/latest/download` 直链而非 GitHub API，不消耗未认证 API 配额。
const String defaultUpdateManifestUrl =
    'https://github.com/zyTheGit/litedl/releases/latest/download/update.json';

typedef ManifestFetcher = Future<String> Function(Uri uri);
typedef ApkFileDownloader = Future<void> Function(
  Uri uri,
  File target,
  void Function(int received, int total) onProgress,
);

/// 更新检查与安装包下载的 HTTP 客户端（`dart:io` 实现，便于单测注入）。
class UpdateHttpClient {
  UpdateHttpClient({HttpClient Function()? httpClientFactory})
      : _factory = httpClientFactory ?? HttpClient.new;

  final HttpClient Function() _factory;

  static const Duration _manifestTimeout = Duration(seconds: 12);
  static const Duration _connectTimeout = Duration(seconds: 10);
  static const int _maxManifestBytes = 64 * 1024;

  Future<String> fetchManifest(Uri uri) async {
    final client = _newClient();
    try {
      final request = await client.getUrl(uri).timeout(_manifestTimeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(_manifestTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('版本检查失败（HTTP ${response.statusCode}）', uri: uri);
      }
      final body = await response.transform(utf8.decoder).join().timeout(_manifestTimeout);
      if (body.length > _maxManifestBytes) {
        throw const FormatException('版本清单过大');
      }
      return body;
    } on TimeoutException {
      throw TimeoutException('检查更新超时');
    } finally {
      client.close(force: true);
    }
  }

  Future<void> downloadApk(
    Uri uri,
    File target,
    void Function(int received, int total) onProgress,
  ) async {
    final client = _newClient();
    final partFile = File('${target.path}.part');
    try {
      final request = await client.getUrl(uri).timeout(_manifestTimeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/octet-stream');
      final response = await request.close().timeout(_manifestTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('下载失败（HTTP ${response.statusCode}）', uri: uri);
      }
      await _writeResponse(response, partFile, onProgress);
      if (target.existsSync()) target.deleteSync();
      partFile.renameSync(target.path);
    } finally {
      if (partFile.existsSync()) {
        runCatchingDelete(partFile);
      }
      client.close(force: true);
    }
  }

  HttpClient _newClient() =>
      _factory()..connectionTimeout = _connectTimeout;

  Future<void> _writeResponse(
    HttpClientResponse response,
    File partFile,
    void Function(int received, int total) onProgress,
  ) async {
    final total = response.contentLength > 0 ? response.contentLength : 0;
    final parent = partFile.parent;
    if (!parent.existsSync()) parent.createSync(recursive: true);
    final sink = partFile.openWrite();
    var received = 0;
    try {
      await for (final chunk in response) {
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, total);
      }
      await sink.flush();
      await sink.close();
    } catch (_) {
      await sink.close();
      rethrow;
    }
    onProgress(received, total > 0 ? total : received);
  }

  /// 删除残留临时文件，失败不掩盖原始异常。
  static void runCatchingDelete(File file) {
    try {
      file.deleteSync();
    } catch (_) {
      // 忽略清理失败，避免掩盖下载错误。
    }
  }
}
