import 'dart:async';

import 'package:flutter/material.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/models/proxy_config.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/core/storage/browser_history_log.dart';
import 'package:litedl/features/browser/browser_proxy_bridge.dart';

class DownloadsController extends ChangeNotifier {
  DownloadsController({
    required this.gateway,
    required this.settingsStore,
    BrowserProxyApplier? proxyApplier,
  }) : _proxyApplier = proxyApplier ?? applyBrowserProxy {
    _config = settingsStore.loadConfig();
    _themeMode = settingsStore.loadThemeMode();
    _blacklist = settingsStore.loadBlacklist();
    _whitelist = settingsStore.loadWhitelist();
    _confirmCrossSiteNavigation =
        settingsStore.loadConfirmCrossSiteNavigation();
    _blockWebRtc = settingsStore.loadBlockWebRtc();
    _proxyConfig = settingsStore.loadProxyConfig();
    browserHistory = BrowserHistoryLog(
      initial: settingsStore.loadBrowserHistory(),
      // 记录变化即刻落盘；写盘失败不打断浏览。
      onChanged: (entries) => unawaited(
        settingsStore.saveBrowserHistory(entries),
      ),
    );
  }

  final DownloadEngineGateway gateway;
  final AppSettingsStore settingsStore;
  final BrowserProxyApplier _proxyApplier;

  /// 浏览记录的唯一状态源：嗅探页记录/查看，设置页清空，共用同一份内存与落盘。
  late final BrowserHistoryLog browserHistory;

  StreamSubscription<List<DownloadTask>>? _sub;
  final ValueNotifier<int> _filterRulesVersion = ValueNotifier<int>(0);
  List<DownloadTask> _tasks = const [];
  late EngineConfig _config;
  late ThemeMode _themeMode;
  late List<FilterRule> _blacklist;
  late List<FilterRule> _whitelist;
  late bool _confirmCrossSiteNavigation;
  late bool _blockWebRtc;
  late ProxyConfig _proxyConfig;
  SystemStatus _systemStatus = const SystemStatus(
    notificationsGranted: true,
    batteryOptimizationIgnored: false,
    isWifiConnected: true,
  );
  bool _initialized = false;

  List<DownloadTask> get tasks => _tasks;
  List<DownloadTask> get activeTasks =>
      _tasks.where((t) => t.status.isActiveTab).toList();
  List<DownloadTask> get completedTasks =>
      _tasks.where((t) => t.status.isCompleted).toList();
  EngineConfig get config => _config;
  ThemeMode get themeMode => _themeMode;
  List<FilterRule> get blacklist => _blacklist;
  List<FilterRule> get whitelist => _whitelist;

  /// 嗅探页跳转到其它站点前是否弹框确认（默认开启）。
  bool get confirmCrossSiteNavigation => _confirmCrossSiteNavigation;
  bool get blockWebRtc => _blockWebRtc;
  ProxyConfig get proxyConfig => _proxyConfig;
  SystemStatus get systemStatus => _systemStatus;
  bool get initialized => _initialized;
  Listenable get filterRulesListenable => _filterRulesVersion;

  Future<void> init() async {
    try {
      await gateway.updateConfig(_config, proxy: _proxyConfig);
      await _proxyApplier(_proxyConfig);
      // 自定义目录授权可能已被撤销：失效即回退默认目录，避免界面与实际写入不一致。
      await verifySaveDirAccess();
      _tasks = await gateway.listTasks();
      _systemStatus = await gateway.checkPermissionsAndBattery();
    } catch (_) {
      // Non-fatal in unit tests or unsupported desktop hosts.
    }
    _initialized = true;
    notifyListeners();

    _sub ??= gateway.taskUpdates.listen(
      (snapshot) {
        if (_taskListsEqual(_tasks, snapshot)) return;
        _tasks = snapshot;
        notifyListeners();
      },
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _filterRulesVersion.dispose();
    browserHistory.dispose();
    super.dispose();
  }

  Future<ProbeResult> probeUrl(
    String url, {
    Map<String, String> headers = const {},
  }) {
    return gateway.probeUrl(url, headers: headers);
  }

  Future<DownloadTask> createTask({
    required String sourceUrl,
    required String selectedVariantUrl,
    required String name,
    required TargetFormat targetFormat,
    Map<String, String> headers = const {},
    String? selectedAudioUrl,
  }) async {
    final created = await gateway.createTask(
      sourceUrl: sourceUrl,
      selectedVariantUrl: selectedVariantUrl,
      name: name,
      targetFormat: targetFormat,
      headers: headers,
      selectedAudioUrl: selectedAudioUrl,
    );
    await refreshTasks();
    return created;
  }

  Future<void> refreshTasks() async {
    _tasks = await gateway.listTasks();
    notifyListeners();
  }

  Future<void> pauseTask(String id) => gateway.pauseTask(id);
  Future<void> resumeTask(String id) => gateway.resumeTask(id);
  Future<void> retryTask(String id) => gateway.retryTask(id);
  Future<void> prioritizeTask(String id) => gateway.prioritizeTask(id);
  Future<void> renameTask(String id, String newName) => gateway.renameTask(id, newName);
  Future<void> switchQuality(
    String id,
    String variantUrl, {
    String? selectedAudioUrl,
  }) =>
      gateway.switchQuality(id, variantUrl, selectedAudioUrl: selectedAudioUrl);

  Future<void> deleteTask(String id, {bool deleteLocalFile = false}) async {
    await gateway.deleteTask(id, deleteLocalFile: deleteLocalFile);
    await refreshTasks();
  }

  Future<void> reorderActiveTasks(int oldIndex, int newIndex) async {
    final active = List<DownloadTask>.from(activeTasks);
    if (oldIndex < 0 || oldIndex >= active.length) return;
    if (newIndex < 0 || newIndex >= active.length || newIndex == oldIndex) {
      return;
    }
    final moved = active.removeAt(oldIndex);
    active.insert(newIndex, moved);

    final completed = completedTasks;
    _tasks = [...active, ...completed];
    notifyListeners();

    await gateway.reorderTasks([
      ...active.map((t) => t.id),
      ...completed.map((t) => t.id),
    ]);
  }

  /// 校验已保存的 SAF 目录是否仍可写；失效则回退默认目录并通知界面，
  /// 避免设置页显示一个实际不会使用的目录（下载会静默落到 Download/LiteDL/）。
  Future<void> verifySaveDirAccess() async {
    final uri = _config.saveDirUri;
    if (uri == null || uri.isEmpty) return;
    if (await gateway.hasSaveDirAccess(uri)) return;
    await updateConfig(_config.copyWith(saveDirUri: ''));
  }

  Future<void> updateConfig(EngineConfig next) async {
    _config = next;
    notifyListeners();
    await settingsStore.saveConfig(next);
    await gateway.updateConfig(next, proxy: _proxyConfig);
  }

  Future<void> setBlockWebRtc(bool value) async {
    if (value == _blockWebRtc) return;
    _blockWebRtc = value;
    notifyListeners();
    await settingsStore.saveBlockWebRtc(value);
  }

  Future<void> updateProxyConfig(ProxyConfig next) async {
    if (next == _proxyConfig) return;
    _proxyConfig = next;
    notifyListeners();
    await settingsStore.saveProxyConfig(next);
    await gateway.updateConfig(_config, proxy: next);
    await _proxyApplier(next);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    await settingsStore.saveThemeMode(mode);
  }

  /// 跨站跳转二次确认开关；关闭后嗅探页直接跳转，不再弹框。
  Future<void> setConfirmCrossSiteNavigation(bool value) async {
    if (value == _confirmCrossSiteNavigation) return;
    _confirmCrossSiteNavigation = value;
    notifyListeners();
    await settingsStore.saveConfirmCrossSiteNavigation(value);
  }

  /// 清空浏览记录（设置页入口）；没有内容可清时不触发重建。
  Future<void> clearBrowserHistory() async {
    if (browserHistory.clear()) notifyListeners();
  }

  Future<void> addFilterRule({required bool isBlacklist, required String keyword}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return;
    final list = isBlacklist ? List<FilterRule>.from(_blacklist) : List<FilterRule>.from(_whitelist);
    if (list.any((r) => r.keyword.toLowerCase() == trimmed.toLowerCase())) return;
    list.add(
      FilterRule(
        id: '${isBlacklist ? 'b' : 'w'}_${DateTime.now().microsecondsSinceEpoch}',
        keyword: trimmed,
        enabled: true,
      ),
    );
    if (isBlacklist) {
      _blacklist = list;
      await settingsStore.saveBlacklist(list);
    } else {
      _whitelist = list;
      await settingsStore.saveWhitelist(list);
    }
    _filterRulesVersion.value++;
    notifyListeners();
  }

  Future<void> toggleFilterRule({required bool isBlacklist, required String id}) async {
    final list = (isBlacklist ? _blacklist : _whitelist)
        .map((r) => r.id == id ? r.copyWith(enabled: !r.enabled) : r)
        .toList();
    if (isBlacklist) {
      _blacklist = list;
      await settingsStore.saveBlacklist(list);
    } else {
      _whitelist = list;
      await settingsStore.saveWhitelist(list);
    }
    _filterRulesVersion.value++;
    notifyListeners();
  }

  Future<void> removeFilterRule({required bool isBlacklist, required String id}) async {
    final list = (isBlacklist ? _blacklist : _whitelist).where((r) => r.id != id).toList();
    if (isBlacklist) {
      _blacklist = list;
      await settingsStore.saveBlacklist(list);
    } else {
      _whitelist = list;
      await settingsStore.saveWhitelist(list);
    }
    _filterRulesVersion.value++;
    notifyListeners();
  }

  Future<void> refreshSystemStatus() async {
    try {
      _systemStatus = await gateway.checkPermissionsAndBattery();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> openBatteryOptimizationSettings() =>
      gateway.openBatteryOptimizationSettings();

  Future<void> openExternalPlayer(String outputPath) =>
      gateway.openExternalPlayer(outputPath);

  Future<void> shareFile(String outputPath) =>
      gateway.shareFile(outputPath);

  /// 打开 SAF 目录选择器；选中后持久化为自定义保存目录。
  Future<String?> pickSaveDirectory() async {
    final uri = await gateway.pickSaveDirectory();
    if (uri != null && uri.isNotEmpty) {
      await updateConfig(_config.copyWith(saveDirUri: uri));
    }
    return uri;
  }
}

bool _taskListsEqual(List<DownloadTask> a, List<DownloadTask> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final x = a[i];
    final y = b[i];
    if (x.id != y.id ||
        x.name != y.name ||
        x.status != y.status ||
        x.queueOrder != y.queueOrder ||
        x.selectedVariantUrl != y.selectedVariantUrl ||
        x.selectedAudioUrl != y.selectedAudioUrl ||
        x.audioLabel != y.audioLabel ||
        x.qualityLabel != y.qualityLabel ||
        x.codecLabel != y.codecLabel ||
        x.targetFormat != y.targetFormat ||
        x.totalBytes != y.totalBytes ||
        x.downloadedBytes != y.downloadedBytes ||
        x.totalUnits != y.totalUnits ||
        x.completedUnits != y.completedUnits ||
        x.progress != y.progress ||
        x.speedBytesPerSec != y.speedBytesPerSec ||
        x.outputPath != y.outputPath ||
        x.errorMsg != y.errorMsg ||
        x.updatedAt != y.updatedAt) {
      return false;
    }
  }
  return true;
}
