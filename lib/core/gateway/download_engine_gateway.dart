import 'package:flutter/services.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/models/proxy_config.dart';

abstract class DownloadEngineGateway {
  Stream<List<DownloadTask>> get taskUpdates;

  Future<ProbeResult> probeUrl(String url, {Map<String, String> headers = const {}});

  /// 嗅探列表第一层轻量探测（元信息速览，不下载分片）。
  Future<SniffSummary> probeSniffSummary(
    String url, {
    Map<String, String> headers = const {},
  });

  Future<DownloadTask> createTask({
    required String sourceUrl,
    required String selectedVariantUrl,
    required String name,
    required TargetFormat targetFormat,
    Map<String, String> headers = const {},
    String? selectedAudioUrl,
  });

  Future<void> pauseTask(String id);
  Future<void> resumeTask(String id);
  Future<void> retryTask(String id);
  Future<void> prioritizeTask(String id);
  Future<void> reorderTasks(List<String> orderedIds);
  Future<void> deleteTask(String id, {bool deleteLocalFile = false});
  Future<void> renameTask(String id, String newName);
  Future<void> switchQuality(String id, String variantUrl, {String? selectedAudioUrl});
  Future<List<DownloadTask>> listTasks();
  Future<void> updateConfig(EngineConfig config, {ProxyConfig? proxy});
  Future<SystemStatus> checkPermissionsAndBattery();
  Future<void> openBatteryOptimizationSettings();
  Future<void> openExternalPlayer(String outputPath);
  Future<void> shareFile(String outputPath);

  /// 打开 SAF 目录选择器，返回持久化的目录树 URI（用户取消返回 null）。
  Future<String?> pickSaveDirectory();

  /// 校验已保存的 SAF 目录是否仍有持久化写权限（用户撤销授权 / 存储移除后为 false）。
  Future<bool> hasSaveDirAccess(String saveDirUri);

  /// 检查已完成任务的输出文件是否仍在，返回其中已不存在的路径。
  ///
  /// 被清理软件删除、用户手动移动或 SAF 授权失效后，列表据此标记「文件已丢失」。
  /// 返回空集合表示全部存在；无原生实现（桌面/测试宿主）同样视为全部存在。
  Future<Set<String>> findMissingFiles(List<String> outputPaths);

  /// 内置浏览器网页缓存占用字节数（WebView HTTP/资源缓存）。
  ///
  /// 不含已下载视频与下载临时分片；无原生实现时返回 0。
  Future<int> getBrowserCacheBytes();

  /// 应用锁可用能力：`BIOMETRIC` / `CREDENTIAL` / `NONE`。
  Future<String> getAppLockCapability();

  /// 拉起系统指纹或锁屏密码验证；验证成功返回 true，取消或失败返回 false。
  Future<bool> authenticateAppLock();

  /// 开启或关闭窗口防截屏与多任务预览保护（Android FLAG_SECURE）。
  Future<void> setSecureScreen(bool enabled);

  /// 暂停全部进行中/排队中任务，或恢复全部已暂停任务。
  Future<void> pauseAllTasks();
  Future<void> resumeAllTasks();

  /// 查询应用缓存与下载目录所在存储的可用空间（字节）。
  Future<int> getAvailableStorageBytes();
}

class MethodChannelDownloadEngineGateway implements DownloadEngineGateway {
  MethodChannelDownloadEngineGateway({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methodChannel = methodChannel ?? const MethodChannel('com.litedl.app/engine'),
        _eventChannel = eventChannel ?? const EventChannel('com.litedl.app/engine/events');

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  Stream<List<DownloadTask>>? _cachedStream;

  @override
  Stream<List<DownloadTask>> get taskUpdates {
    return _cachedStream ??= _eventChannel.receiveBroadcastStream().map((event) {
      final list = event as List<dynamic>? ?? const [];
      return list
          .whereType<Map<Object?, Object?>>()
          .map((e) => DownloadTask.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    });
  }

  @override
  Future<ProbeResult> probeUrl(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    final result = await _methodChannel.invokeMapMethod<String, dynamic>('probeUrl', {
      'url': url,
      'headers': headers,
    });
    return ProbeResult.fromMap(result ?? const <String, dynamic>{});
  }

  @override
  Future<SniffSummary> probeSniffSummary(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    final result = await _methodChannel.invokeMapMethod<String, dynamic>(
      'probeSniffSummary',
      {'url': url, 'headers': headers},
    );
    return SniffSummary.fromMap(result ?? const <String, dynamic>{});
  }

  @override
  Future<DownloadTask> createTask({
    required String sourceUrl,
    required String selectedVariantUrl,
    required String name,
    required TargetFormat targetFormat,
    Map<String, String> headers = const {},
    String? selectedAudioUrl,
  }) async {
    final result = await _methodChannel.invokeMapMethod<String, dynamic>('createTask', {
      'sourceUrl': sourceUrl,
      'selectedVariantUrl': selectedVariantUrl,
      'name': name,
      'targetFormat': targetFormat.wire,
      'headers': headers,
      if (selectedAudioUrl != null && selectedAudioUrl.isNotEmpty)
        'selectedAudioUrl': selectedAudioUrl,
    });
    return DownloadTask.fromMap(result ?? const <String, dynamic>{});
  }

  @override
  Future<void> pauseTask(String id) =>
      _methodChannel.invokeMethod<void>('pauseTask', {'id': id});

  @override
  Future<void> resumeTask(String id) =>
      _methodChannel.invokeMethod<void>('resumeTask', {'id': id});

  @override
  Future<void> retryTask(String id) =>
      _methodChannel.invokeMethod<void>('retryTask', {'id': id});

  @override
  Future<void> prioritizeTask(String id) =>
      _methodChannel.invokeMethod<void>('prioritizeTask', {'id': id});

  @override
  Future<void> reorderTasks(List<String> orderedIds) =>
      _methodChannel.invokeMethod<void>('reorderTasks', {'orderedIds': orderedIds});

  @override
  Future<void> deleteTask(String id, {bool deleteLocalFile = false}) =>
      _methodChannel.invokeMethod<void>('deleteTask', {
        'id': id,
        'deleteLocalFile': deleteLocalFile,
      });

  @override
  Future<void> renameTask(String id, String newName) =>
      _methodChannel.invokeMethod<void>('renameTask', {
        'id': id,
        'newName': newName,
      });

  @override
  Future<void> switchQuality(
    String id,
    String variantUrl, {
    String? selectedAudioUrl,
  }) =>
      _methodChannel.invokeMethod<void>('switchQuality', {
        'id': id,
        'variantUrl': variantUrl,
        if (selectedAudioUrl != null && selectedAudioUrl.isNotEmpty)
          'selectedAudioUrl': selectedAudioUrl,
      });

  @override
  Future<List<DownloadTask>> listTasks() async {
    final raw = await _methodChannel.invokeListMethod<dynamic>('listTasks') ?? const [];
    return raw
        .whereType<Map<Object?, Object?>>()
        .map((e) => DownloadTask.fromMap(Map<String, dynamic>.from(e)))
        .toList();
  }

  @override
  Future<void> updateConfig(EngineConfig config, {ProxyConfig? proxy}) =>
      _methodChannel.invokeMethod<void>('updateConfig', {
        'maxThreads': config.maxThreads,
        'maxConcurrentTasks': config.maxConcurrentTasks,
        'maxBytesPerSec': config.maxBytesPerSec,
        'wifiOnly': config.wifiOnly,
        'preferH265': config.preferH265,
        'completionVibration': config.completionVibration,
        'completionSound': config.completionSound,
        'saveDirUri': config.saveDirUri,
        if (proxy != null) ...{
          'proxyMode': proxy.mode.wire,
          'proxyHost': proxy.host.trim(),
          'proxyPort': proxy.port,
        },
      });

  @override
  Future<SystemStatus> checkPermissionsAndBattery() async {
    final raw = await _methodChannel
        .invokeMapMethod<String, dynamic>('checkPermissionsAndBattery');
    return SystemStatus.fromMap(raw ?? const <String, dynamic>{});
  }

  @override
  Future<void> openBatteryOptimizationSettings() =>
      _methodChannel.invokeMethod<void>('openBatteryOptimizationSettings');

  @override
  Future<void> openExternalPlayer(String outputPath) =>
      _methodChannel.invokeMethod<void>('openExternalPlayer', {'outputPath': outputPath});

  @override
  Future<void> shareFile(String outputPath) =>
      _methodChannel.invokeMethod<void>('shareFile', {'outputPath': outputPath});

  @override
  Future<String?> pickSaveDirectory() async {
    return await _methodChannel.invokeMethod<String>('pickSaveDirectory');
  }

  @override
  Future<bool> hasSaveDirAccess(String saveDirUri) async {
    final ok = await _methodChannel.invokeMethod<bool>(
      'hasSaveDirAccess',
      {'saveDirUri': saveDirUri},
    );
    return ok ?? false;
  }

  @override
  Future<Set<String>> findMissingFiles(List<String> outputPaths) async {
    if (outputPaths.isEmpty) return const <String>{};
    try {
      final raw = await _methodChannel.invokeMapMethod<String, dynamic>(
        'checkFilesExist',
        {'paths': outputPaths},
      );
      if (raw == null) return const <String>{};
      return {
        for (final entry in raw.entries)
          if (entry.value != true) entry.key,
      };
    } on MissingPluginException {
      // 桌面/测试宿主没有原生实现：视为全部存在，避免误标丢失。
      return const <String>{};
    }
  }

  @override
  Future<int> getBrowserCacheBytes() async {
    try {
      final raw = await _methodChannel.invokeMethod<num>('getBrowserCacheSize');
      return (raw ?? 0).toInt();
    } on MissingPluginException {
      return 0;
    }
  }

  @override
  Future<String> getAppLockCapability() async {
    try {
      final raw =
          await _methodChannel.invokeMethod<String>('getAppLockCapability');
      return raw ?? 'NONE';
    } on MissingPluginException {
      return 'NONE';
    }
  }

  @override
  Future<bool> authenticateAppLock() async {
    try {
      final ok = await _methodChannel.invokeMethod<bool>('authenticateAppLock');
      return ok ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> setSecureScreen(bool enabled) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'setSecureScreen',
        {'enabled': enabled},
      );
    } on MissingPluginException {
      // 桌面/测试宿主无原生窗口标志能力。
    }
  }

  @override
  Future<void> pauseAllTasks() async {
    try {
      await _methodChannel.invokeMethod<void>('pauseAllTasks');
    } on MissingPluginException {
      // 忽略桌面/测试宿主无实现。
    }
  }

  @override
  Future<void> resumeAllTasks() async {
    try {
      await _methodChannel.invokeMethod<void>('resumeAllTasks');
    } on MissingPluginException {
      // 忽略桌面/测试宿主无实现。
    }
  }

  @override
  Future<int> getAvailableStorageBytes() async {
    try {
      final raw = await _methodChannel.invokeMethod<num>('getAvailableStorageBytes');
      return (raw ?? 0).toInt();
    } on MissingPluginException {
      return 0;
    }
  }
}
