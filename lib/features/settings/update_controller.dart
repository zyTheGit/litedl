import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:litedl/core/gateway/update_gateway.dart';
import 'package:litedl/core/gateway/update_http_client.dart';
import 'package:litedl/core/models/update_manifest.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/settings/update_downloader.dart';
import 'package:litedl/features/settings/update_phase.dart';

export 'package:litedl/features/settings/update_phase.dart';

/// 应用内更新状态机：轮询版本清单 → 本地通知/弹窗提醒 → 下载校验 → 调起系统安装器。
///
/// 自动路径遵循「忽略此版本」与「自动检查」设置；手动检查即使版本被忽略也会提示。
class UpdateController extends ChangeNotifier {
  UpdateController({
    required this.gateway,
    required AppSettingsStore settingsStore,
    ManifestFetcher? fetchManifest,
    ApkFileDownloader? downloadApk,
    this.manifestUrl = defaultUpdateManifestUrl,
    this.checkInterval = const Duration(hours: 6),
    this.resumeThrottle = const Duration(minutes: 30),
    DateTime Function()? now,
  })  : _settings = settingsStore,
        _fetchManifest = fetchManifest ?? UpdateHttpClient().fetchManifest,
        _downloader = UpdateApkDownloader(
          gateway: gateway,
          downloadApk: downloadApk ?? UpdateHttpClient().downloadApk,
        ),
        _now = now ?? DateTime.now;

  final UpdateGateway gateway;
  final String manifestUrl;
  final Duration checkInterval;
  final Duration resumeThrottle;
  final AppSettingsStore _settings;
  final ManifestFetcher _fetchManifest;
  final UpdateApkDownloader _downloader;
  final DateTime Function() _now;

  AppVersionInfo _currentVersion = AppVersionInfo.unknown;
  List<String> _abis = const [];
  UpdateManifest? _manifest;
  UpdateApkAsset? _asset;
  String? _selectedAbi;
  UpdatePhase _phase = UpdatePhase.idle;
  UpdateFailedOp _failedOp = UpdateFailedOp.check;
  String? _errorMessage;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  int _lastProgressNotifyBytes = 0;
  String? _apkPath;
  bool _autoCheck = true;
  int _skippedVersionCode = 0;
  int _dialogRequestSeq = 0;
  bool _sessionDismissed = false;
  int _notifiedVersionCode = 0;
  bool _pendingInstallAfterPermission = false;
  bool _disposed = false;
  int _checkGeneration = 0;
  int _downloadGeneration = 0;
  DateTime? _lastCheckAt;
  Timer? _pollTimer;

  AppVersionInfo get currentVersion => _currentVersion;
  UpdateManifest? get manifest => _manifest;
  UpdatePhase get phase => _phase;
  String? get errorMessage => _errorMessage;
  int get downloadedBytes => _downloadedBytes;
  int get totalBytes => _totalBytes;
  String? get apkPath => _apkPath;
  bool get autoCheck => _autoCheck;
  int get dialogRequestSeq => _dialogRequestSeq;
  bool get isSkipped =>
      _manifest != null && _skippedVersionCode == _manifest!.versionCode;

  double? get downloadProgress {
    if (_totalBytes <= 0) return null;
    return (_downloadedBytes / _totalBytes).clamp(0.0, 1.0);
  }

  bool get _shouldAutoPrompt =>
      _autoCheck &&
      _phase == UpdatePhase.available &&
      _manifest != null &&
      !isSkipped &&
      !_sessionDismissed;

  /// 设置页板块标题栏摘要。
  String get panelSummary => updatePanelSummary(
        phase: _phase,
        failedOp: _failedOp,
        currentVersionName: _currentVersion.versionName,
        manifestVersionName: _manifest?.versionName,
        isSkipped: isSkipped,
        progress: downloadProgress,
      );

  /// 读取设置与当前版本并启动前台定时轮询；[startPolling] 仅供 Widget 测试关闭定时器。
  Future<void> init({bool startPolling = true}) async {
    _autoCheck = _settings.loadAutoUpdateCheck();
    _skippedVersionCode = _settings.loadSkippedUpdateVersion();
    try {
      _currentVersion = await gateway.getCurrentVersion();
      _abis = await gateway.getSupportedAbis();
    } catch (_) {
      // 平台能力不可用时保持 unknown，检查更新会被安全跳过。
    }
    if (startPolling) {
      _pollTimer = Timer.periodic(checkInterval, (_) {
        if (_autoCheck) unawaited(checkForUpdate());
      });
    }
    _notify();
  }

  /// 冷启动与回到前台：恢复安装权限后继续安装；按节流间隔轮询版本清单。
  Future<void> handleAppResumed() async {
    if (_disposed) return;
    if (_pendingInstallAfterPermission) {
      _pendingInstallAfterPermission = false;
      if (await gateway.hasInstallPermission()) {
        await install();
        return;
      }
    }
    if (!_autoCheck || !_currentVersion.isKnown || _disposed) return;
    final now = _now();
    final last = _lastCheckAt;
    if (last == null || now.difference(last) >= resumeThrottle) {
      await checkForUpdate();
      return;
    }
    if (_shouldAutoPrompt) {
      _dialogRequestSeq++;
      _notify();
    }
  }

  /// 拉取版本清单并比较 versionCode；返回本次检查是否成功。
  Future<bool> checkForUpdate({bool manual = false}) async {
    if (_disposed) return false;
    if (_phase == UpdatePhase.checking || _phase == UpdatePhase.downloading) {
      return false;
    }
    if (!_currentVersion.isKnown) {
      if (manual) _setFailed(UpdateFailedOp.check, '无法读取当前应用版本');
      return false;
    }
    final previousPhase = _phase;
    final generation = ++_checkGeneration;
    _phase = UpdatePhase.checking;
    _errorMessage = null;
    _notify();
    try {
      final body = await _fetchManifest(Uri.parse(manifestUrl));
      if (_disposed || generation != _checkGeneration) return false;
      final manifest = UpdateManifest.tryParse(body);
      if (manifest == null) throw const FormatException('版本清单格式无效');
      _lastCheckAt = _now();
      if (!manifest.isNewerThan(_currentVersion.versionCode)) {
        _clearAvailable();
        _phase = UpdatePhase.upToDate;
        _notify();
        return true;
      }
      await _applyAvailableManifest(manifest, manual: manual);
      return true;
    } catch (error) {
      if (_disposed || generation != _checkGeneration) return false;
      _errorMessage =
          describeUpdateError(error, fallback: '检查更新失败，请稍后重试');
      final keepAvailable =
          _manifest != null && previousPhase == UpdatePhase.available;
      _phase = keepAvailable
          ? previousPhase
          : (manual ? UpdatePhase.failed : UpdatePhase.idle);
      if (!keepAvailable && manual) _failedOp = UpdateFailedOp.check;
      _notify();
      return false;
    }
  }

  /// 关闭本次会话的提醒（「稍后」）。冷启动后仍会再次提醒。
  void dismissForNow() {
    _sessionDismissed = true;
    _notify();
  }

  /// 忽略当前新版本：自动检查不再提示，直到发布更高 versionCode。
  Future<void> skipThisVersion() async {
    final manifest = _manifest;
    if (manifest == null) return;
    _skippedVersionCode = manifest.versionCode;
    _sessionDismissed = true;
    await _settings.saveSkippedUpdateVersion(manifest.versionCode);
    _notify();
  }

  Future<void> setAutoCheck(bool value) async {
    if (_autoCheck == value) return;
    _autoCheck = value;
    await _settings.saveAutoUpdateCheck(value);
    if (value) {
      _lastCheckAt = null;
      unawaited(checkForUpdate());
    }
    _notify();
  }

  /// 下载当前新版本对应设备 ABI 的安装包并校验 SHA-256。
  Future<void> startDownload() async {
    final manifest = _manifest;
    final asset = _asset;
    if (_disposed || manifest == null || _phase == UpdatePhase.downloading) {
      return;
    }
    if (asset == null) {
      _setFailed(
        UpdateFailedOp.download,
        '当前设备架构（${_abis.isEmpty ? '未知' : _abis.join('/')}）暂无匹配安装包',
      );
      return;
    }
    final generation = ++_downloadGeneration;
    _phase = UpdatePhase.downloading;
    _failedOp = UpdateFailedOp.download;
    _errorMessage = null;
    _apkPath = null;
    _downloadedBytes = 0;
    _lastProgressNotifyBytes = 0;
    _totalBytes = asset.size;
    _notify();
    try {
      final file = await _downloader.ensureDownloaded(
        manifest: manifest,
        asset: asset,
        abi: _selectedAbi,
        onProgress: (received, total) {
          if (_disposed || generation != _downloadGeneration) return;
          _onDownloadProgress(received, total);
        },
      );
      if (_disposed || generation != _downloadGeneration) return;
      _finishDownload(file);
    } catch (error) {
      if (_disposed || generation != _downloadGeneration) return;
      _setFailed(
        UpdateFailedOp.download,
        describeUpdateError(error, fallback: '下载失败，请检查网络后重试'),
      );
    }
  }

  /// 调起系统安装器；未授权「安装未知应用」时跳转设置页，返回后自动继续安装。
  Future<bool> install() async {
    final path = _apkPath;
    if (_disposed || path == null || _phase != UpdatePhase.readyToInstall) {
      return false;
    }
    _errorMessage = null;
    try {
      if (!await gateway.hasInstallPermission()) {
        _pendingInstallAfterPermission = true;
        await gateway.openUnknownSourcesSettings();
        return true;
      }
      final result = await gateway.installApk(path);
      if (result == InstallStartResult.needPermission) {
        _pendingInstallAfterPermission = true;
        await gateway.openUnknownSourcesSettings();
      }
      return true;
    } catch (error) {
      _failedOp = UpdateFailedOp.install;
      _errorMessage = describeUpdateError(error, fallback: '无法调起系统安装器');
      _notify();
      return false;
    }
  }

  /// 失败后按失败环节重试：检查 / 下载 / 安装。
  Future<void> retry() async {
    if (_phase != UpdatePhase.failed) return;
    switch (_failedOp) {
      case UpdateFailedOp.check:
        await checkForUpdate(manual: true);
      case UpdateFailedOp.download:
        await startDownload();
      case UpdateFailedOp.install:
        await install();
    }
  }

  Future<void> _applyAvailableManifest(
    UpdateManifest manifest, {
    required bool manual,
  }) async {
    _manifest = manifest;
    _selectedAbi = null;
    _asset = null;
    for (final abi in _abis) {
      final asset = manifest.apks[abi];
      if (asset != null) {
        _selectedAbi = abi;
        _asset = asset;
        break;
      }
    }
    _apkPath = null;
    _downloadedBytes = 0;
    _totalBytes = _asset?.size ?? 0;
    _phase = UpdatePhase.available;
    _failedOp = UpdateFailedOp.check;
    _errorMessage = null;
    _sessionDismissed = false;
    if (_notifiedVersionCode != manifest.versionCode) {
      _notifiedVersionCode = manifest.versionCode;
      try {
        await gateway.notifyUpdateAvailable(
          versionName: manifest.versionName,
          text: manifest.notificationText,
        );
      } catch (_) {
        // 本地通知失败不影响应用内弹窗提醒。
      }
    }
    if (manual || _shouldAutoPrompt) {
      _dialogRequestSeq++;
    }
    _notify();
  }

  void _onDownloadProgress(int received, int total) {
    _downloadedBytes = received;
    if (total > 0) _totalBytes = total;
    final finished = total > 0 && received >= total;
    if (!finished && received - _lastProgressNotifyBytes < 64 * 1024) return;
    _lastProgressNotifyBytes = received;
    _notify();
  }

  void _finishDownload(File file) {
    final bytes = file.lengthSync();
    _apkPath = file.path;
    _downloadedBytes = bytes;
    if (_totalBytes <= 0) _totalBytes = bytes;
    _failedOp = UpdateFailedOp.install;
    _errorMessage = null;
    _phase = UpdatePhase.readyToInstall;
    _notify();
  }

  void _clearAvailable() {
    _manifest = null;
    _asset = null;
    _selectedAbi = null;
    _apkPath = null;
    _downloadedBytes = 0;
    _totalBytes = 0;
    _errorMessage = null;
  }

  void _setFailed(UpdateFailedOp op, String message) {
    _failedOp = op;
    _errorMessage = message;
    _phase = UpdatePhase.failed;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    super.dispose();
  }
}
