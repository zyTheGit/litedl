import 'dart:async';

import 'package:flutter/material.dart';
import 'package:litedl/core/gateway/download_engine_gateway.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/models/proxy_config.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/core/storage/browser_history_log.dart';
import 'package:litedl/features/browser/browser_bookmarks_store.dart';
import 'package:litedl/features/browser/browser_proxy_bridge.dart';
import 'package:litedl/features/downloads/downloads_diff_utils.dart';

class DownloadsController extends ChangeNotifier {
  static const _adBlockPresetKeywords = <String>[
    'doubleclick.net',
    'googlesyndication.com',
    'adservice.google.com',
    'adserver',
    'adnetwork',
    '/ads/',
    '/advert/',
    'popunder',
    'preroll',
    'bannerad',
  ];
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
    _confirmExitCleanup = settingsStore.loadConfirmExitCleanup();
    _clipboardLinkDetection = settingsStore.loadClipboardLinkDetection();
    _blockWebRtc = settingsStore.loadBlockWebRtc();
    _appLockEnabled = settingsStore.loadAppLock();
    _proxyConfig = settingsStore.loadProxyConfig();
    _searchEngine = settingsStore.loadSearchEngine();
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
  late final BrowserBookmarksStore browserBookmarks =
      BrowserBookmarksStore(settingsStore.rawPrefs);

  StreamSubscription<List<DownloadTask>>? _sub;
  final ValueNotifier<int> _filterRulesVersion = ValueNotifier<int>(0);
  List<DownloadTask> _tasks = const [];
  late EngineConfig _config;
  late ThemeMode _themeMode;
  late List<FilterRule> _blacklist;
  late List<FilterRule> _whitelist;
  late bool _confirmCrossSiteNavigation;
  late bool _confirmExitCleanup;
  late bool _clipboardLinkDetection;
  int _browserCacheBytes = 0;
  bool _browserCacheDirty = false;
  late bool _blockWebRtc;
  late bool _appLockEnabled;
  bool _authInFlight = false;
  late ProxyConfig _proxyConfig;
  late SearchEngineConfig _searchEngine;
  SystemStatus _systemStatus = const SystemStatus(
    notificationsGranted: true,
    batteryOptimizationIgnored: false,
    isWifiConnected: true,
  );
  bool _initialized = false;
  Set<String> _missingOutputPaths = const <String>{};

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
  bool get confirmExitCleanup => _confirmExitCleanup;
  bool get clipboardLinkDetection => _clipboardLinkDetection;
  bool get hasBrowserCleanupData =>
      browserHistory.length > 0 || _browserCacheBytes > 0 || _browserCacheDirty;
  bool get blockWebRtc => _blockWebRtc;
  bool get appLockEnabled => _appLockEnabled;

  /// 是否正在等待系统验证；应用锁据此区分「自己拉起的验证」与真正切后台。
  bool get authInFlight => _authInFlight;
  ProxyConfig get proxyConfig => _proxyConfig;
  SearchEngineConfig get searchEngine => _searchEngine;
  SystemStatus get systemStatus => _systemStatus;
  bool get initialized => _initialized;
  Listenable get filterRulesListenable => _filterRulesVersion;

  /// 已完成任务的输出文件是否已被外部删除/移动（列表据此标记「文件已丢失」）。
  bool isOutputMissing(String? outputPath) =>
      outputPath != null && _missingOutputPaths.contains(outputPath);

  Future<void> init() async {
    try {
      await gateway.updateConfig(_config, proxy: _proxyConfig);
      await _proxyApplier(_proxyConfig);
      // 自定义目录授权可能已被撤销：失效即回退默认目录，避免界面与实际写入不一致。
      await verifySaveDirAccess();
      _tasks = await gateway.listTasks();
      _systemStatus = await gateway.checkPermissionsAndBattery();
      await gateway.setSecureScreen(_appLockEnabled);
      await refreshMissingFiles();
      _browserCacheBytes = await gateway.getBrowserCacheBytes();
    } catch (_) {
      // Non-fatal in unit tests or unsupported desktop hosts.
    }
    _initialized = true;
    notifyListeners();

    _sub ??= gateway.taskUpdates.listen(
      (snapshot) {
        if (taskListsEqual(_tasks, snapshot)) return;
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

  /// 重新核对已完成任务的输出文件是否存在；结果有变化才通知界面。
  Future<void> refreshMissingFiles() async {
    final paths = [
      for (final task in _tasks)
        if (task.status.isCompleted &&
            task.outputPath != null &&
            task.outputPath!.isNotEmpty)
          task.outputPath!,
    ];
    final missing = await gateway.findMissingFiles(paths);
    if (stringSetEquals(missing, _missingOutputPaths)) return;
    _missingOutputPaths = missing;
    notifyListeners();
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

  /// 开启应用锁需先通过系统验证；关闭不验证（用户此刻已在应用内）。
  Future<AppLockToggleResult> setAppLockEnabled(bool value) async {
    if (value == _appLockEnabled) return AppLockToggleResult.updated;
    if (value) {
      final capability = await gateway.getAppLockCapability();
      if (capability == 'NONE') return AppLockToggleResult.unavailable;
      if (!await _authenticate()) return AppLockToggleResult.cancelled;
    }
    _appLockEnabled = value;
    notifyListeners();
    await settingsStore.saveAppLock(value);
    await gateway.setSecureScreen(value);
    return AppLockToggleResult.updated;
  }

  /// 锁屏页/冷启动时调用；成功后由 AppLockGate 负责解锁界面。
  Future<bool> unlockWithAuth() => _authenticate();

  Future<bool> _authenticate() async {
    if (_authInFlight) return false;
    _authInFlight = true;
    try {
      return await gateway.authenticateAppLock();
    } finally {
      _authInFlight = false;
    }
  }

  Future<int> getBrowserCacheBytes() async {
    final bytes = await gateway.getBrowserCacheBytes();
    _browserCacheBytes = bytes;
    return bytes;
  }

  void markBrowserCacheDirty() {
    if (_browserCacheDirty) return;
    _browserCacheDirty = true;
    notifyListeners();
  }

  void markBrowserCacheCleared() {
    if (_browserCacheBytes == 0 && !_browserCacheDirty) return;
    _browserCacheBytes = 0;
    _browserCacheDirty = false;
    notifyListeners();
  }

  Future<int> getAvailableStorageBytes() => gateway.getAvailableStorageBytes();

  Future<void> pauseAllTasks() => gateway.pauseAllTasks();

  Future<void> resumeAllTasks() => gateway.resumeAllTasks();

  Future<void> pauseTasks(Iterable<String> ids) async {
    for (final id in ids) {
      await gateway.pauseTask(id);
    }
  }

  Future<void> resumeTasks(Iterable<String> ids) async {
    for (final id in ids) {
      await gateway.resumeTask(id);
    }
  }

  Future<void> retryTasks(Iterable<String> ids) async {
    for (final id in ids) {
      await gateway.retryTask(id);
    }
  }

  Future<void> deleteTasks(
    Iterable<String> ids, {
    bool deleteLocalFile = false,
  }) async {
    for (final id in ids) {
      await gateway.deleteTask(id, deleteLocalFile: deleteLocalFile);
    }
  }

  /// 批量导入多条链接：逐条探测并入队，单条失败不影响其余条目。
  Future<int> importBatchUrls(
    List<String> urls,
    TargetFormat format, {
    Map<String, String> headers = const {},
  }) async {
    var created = 0;
    for (final url in urls) {
      try {
        final probe = await gateway.probeUrl(url, headers: headers);
        if (probe.isDrm || probe.isLive) continue;
        final variant = probe.variants.isNotEmpty ? probe.variants.first : null;
        await gateway.createTask(
          sourceUrl: url,
          name: probe.suggestedName,
          targetFormat: probe.sourceType == SourceType.m3u8
              ? format
              : (probe.sourceType == SourceType.mkv
                  ? TargetFormat.mkv
                  : TargetFormat.mp4),
          headers: headers,
          selectedVariantUrl: variant?.url ?? url,
          selectedAudioUrl: variant?.defaultAudioTrack?.url,
        );
        created++;
      } on Object {
        // 跳过无法解析的无效链接
      }
    }
    return created;
  }

  Future<void> updateProxyConfig(ProxyConfig next) async {
    if (next == _proxyConfig) return;
    _proxyConfig = next;
    notifyListeners();
    await settingsStore.saveProxyConfig(next);
    await gateway.updateConfig(_config, proxy: next);
    await _proxyApplier(next);
  }

  Future<void> updateSearchEngine(SearchEngineConfig next) async {
    if (next == _searchEngine) return;
    _searchEngine = next;
    notifyListeners();
    await settingsStore.saveSearchEngine(next);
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

  Future<void> setConfirmExitCleanup(bool value) async {
    if (value == _confirmExitCleanup) return;
    _confirmExitCleanup = value;
    notifyListeners();
    await settingsStore.saveConfirmExitCleanup(value);
  }

  Future<void> setClipboardLinkDetection(bool value) async {
    if (value == _clipboardLinkDetection) return;
    _clipboardLinkDetection = value;
    notifyListeners();
    await settingsStore.saveClipboardLinkDetection(value);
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

  Future<void> replaceFilterRules({
    required List<FilterRule> blacklist,
    required List<FilterRule> whitelist,
  }) async {
    _blacklist = blacklist;
    _whitelist = whitelist;
    await settingsStore.saveBlacklist(blacklist);
    await settingsStore.saveWhitelist(whitelist);
    _filterRulesVersion.value++;
    notifyListeners();
  }

  Future<int> addAdvertisingRulePreset() async {
    final existing = _blacklist.map((rule) => rule.keyword.toLowerCase()).toSet();
    final next = List<FilterRule>.from(_blacklist);
    var added = 0;
    for (final keyword in _adBlockPresetKeywords) {
      if (!existing.add(keyword.toLowerCase())) continue;
      next.add(FilterRule(
        id: 'b_${DateTime.now().microsecondsSinceEpoch}_$added',
        keyword: keyword,
        enabled: true,
      ));
      added++;
    }
    if (added == 0) return 0;
    _blacklist = next;
    await settingsStore.saveBlacklist(next);
    _filterRulesVersion.value++;
    notifyListeners();
    return added;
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

enum AppLockToggleResult { updated, cancelled, unavailable }
