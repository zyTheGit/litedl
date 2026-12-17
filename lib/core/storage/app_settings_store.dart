import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:litedl/core/models/browser_history_entry.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/core/models/proxy_config.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettingsStore {
  AppSettingsStore._(this._prefs);

  final SharedPreferences _prefs;

  SharedPreferences get rawPrefs => _prefs;

  static Future<AppSettingsStore> create() async {
    final prefs = await SharedPreferences.getInstance();
    return AppSettingsStore._(prefs);
  }

  static const _kMaxThreads = 'cfg_max_threads';
  static const _kMaxConcurrent = 'cfg_max_concurrent';
  static const _kMaxBytesPerSec = 'cfg_max_bytes_per_sec';
  static const _kWifiOnly = 'cfg_wifi_only';
  static const _kPreferH265 = 'cfg_prefer_h265';
  static const _kCompletionVibration = 'cfg_completion_vibration';
  static const _kCompletionSound = 'cfg_completion_sound';
  static const _kDefaultFormat = 'cfg_default_format';
  static const _kSaveDirUri = 'cfg_save_dir_uri';
  static const _kThemeMode = 'cfg_theme_mode';
  static const _kBlacklist = 'cfg_sniff_blacklist';
  static const _kWhitelist = 'cfg_sniff_whitelist';
  static const _kHistory = 'cfg_browser_history';
  static const _kConfirmCrossSite = 'cfg_confirm_cross_site';
  static const _kConfirmExitCleanup = 'cfg_confirm_exit_cleanup';
  static const _kClipboardLinkDetection = 'cfg_clipboard_link_detection';
  static const _kBlockWebRtc = 'cfg_block_webrtc';
  static const _kAppLock = 'cfg_app_lock';
  static const _kProxyMode = 'cfg_proxy_mode';
  static const _kProxyHost = 'cfg_proxy_host';
  static const _kProxyPort = 'cfg_proxy_port';
  static const _kSearchEngineMode = 'cfg_search_engine_mode';
  static const _kSearchEngineCustom = 'cfg_search_engine_custom';
  static const _kSearchEngineCustomName = 'cfg_search_engine_custom_name';
  static const _kSearchEngineCustomIconPath =
      'cfg_search_engine_custom_icon_path';
  static const _kAutoUpdateCheck = 'cfg_auto_update_check';
  static const _kSkippedUpdateVersion = 'cfg_skipped_update_version';

  EngineConfig loadConfig() {
    return EngineConfig(
      maxThreads: _prefs.getInt(_kMaxThreads) ?? 8,
      maxConcurrentTasks: _prefs.getInt(_kMaxConcurrent) ?? 2,
      maxBytesPerSec: _prefs.getInt(_kMaxBytesPerSec) ?? 0,
      wifiOnly: _prefs.getBool(_kWifiOnly) ?? true,
      preferH265: _prefs.getBool(_kPreferH265) ?? true,
      completionVibration: _prefs.getBool(_kCompletionVibration) ?? true,
      completionSound: _prefs.getBool(_kCompletionSound) ?? true,
      defaultFormat: TargetFormat.fromWire(_prefs.getString(_kDefaultFormat)),
      saveDirUri: _prefs.getString(_kSaveDirUri),
    ).copyWith();
  }

  Future<void> saveConfig(EngineConfig config) async {
    await _prefs.setInt(_kMaxThreads, config.maxThreads);
    await _prefs.setInt(_kMaxConcurrent, config.maxConcurrentTasks);
    await _prefs.setInt(_kMaxBytesPerSec, config.maxBytesPerSec);
    await _prefs.setBool(_kWifiOnly, config.wifiOnly);
    await _prefs.setBool(_kPreferH265, config.preferH265);
    await _prefs.setBool(_kCompletionVibration, config.completionVibration);
    await _prefs.setBool(_kCompletionSound, config.completionSound);
    await _prefs.setString(_kDefaultFormat, config.defaultFormat.wire);
    if (config.saveDirUri != null) {
      await _prefs.setString(_kSaveDirUri, config.saveDirUri!);
    }
  }

  ThemeMode loadThemeMode() {
    return switch (_prefs.getString(_kThemeMode)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    final wire = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _prefs.setString(_kThemeMode, wire);
  }

  List<FilterRule> loadBlacklist() {
    final raw = _prefs.getString(_kBlacklist);
    if (raw == null) {
      return const [
        FilterRule(id: 'b1', keyword: 'ad', enabled: true),
        FilterRule(id: 'b2', keyword: 'preview', enabled: true),
        FilterRule(id: 'b3', keyword: 'doubleclick', enabled: true),
      ];
    }
    return _decodeRules(raw);
  }

  Future<void> saveBlacklist(List<FilterRule> rules) =>
      _prefs.setString(_kBlacklist, _encodeRules(rules));

  List<FilterRule> loadWhitelist() {
    final raw = _prefs.getString(_kWhitelist);
    if (raw == null) {
      return const [
        FilterRule(id: 'w1', keyword: '1080', enabled: false),
        FilterRule(id: 'w2', keyword: 'master', enabled: false),
      ];
    }
    return _decodeRules(raw);
  }

  Future<void> saveWhitelist(List<FilterRule> rules) =>
      _prefs.setString(_kWhitelist, _encodeRules(rules));

  /// 浏览记录（嗅探浏览器），JSON 数组存单个键，读取时坏数据降级为空列表。
  List<BrowserHistoryEntry> loadBrowserHistory() =>
      BrowserHistoryEntry.decodeList(_prefs.getString(_kHistory));

  Future<void> saveBrowserHistory(List<BrowserHistoryEntry> entries) =>
      _prefs.setString(_kHistory, BrowserHistoryEntry.encodeList(entries));

  /// 跨站跳转二次确认，默认开启（未写过配置时也返回 true）。
  bool loadConfirmCrossSiteNavigation() =>
      _prefs.getBool(_kConfirmCrossSite) ?? true;

  Future<void> saveConfirmCrossSiteNavigation(bool value) =>
      _prefs.setBool(_kConfirmCrossSite, value);

  /// 退出前有浏览历史/缓存时弹窗确认是否清理，默认开启。
  bool loadConfirmExitCleanup() => _prefs.getBool(_kConfirmExitCleanup) ?? true;

  Future<void> saveConfirmExitCleanup(bool value) =>
      _prefs.setBool(_kConfirmExitCleanup, value);

  /// 前台自动识别剪贴板视频链接，默认开启；只在 App resumed 时读取。
  bool loadClipboardLinkDetection() =>
      _prefs.getBool(_kClipboardLinkDetection) ?? true;

  Future<void> saveClipboardLinkDetection(bool value) =>
      _prefs.setBool(_kClipboardLinkDetection, value);

  /// 防 WebRTC 泄露 IP，默认开启。
  bool loadBlockWebRtc() => _prefs.getBool(_kBlockWebRtc) ?? true;

  Future<void> saveBlockWebRtc(bool value) =>
      _prefs.setBool(_kBlockWebRtc, value);

  /// 应用锁，默认关闭。
  bool loadAppLock() => _prefs.getBool(_kAppLock) ?? false;

  Future<void> saveAppLock(bool value) => _prefs.setBool(_kAppLock, value);

  ProxyConfig loadProxyConfig() => ProxyConfig(
    mode: ProxyMode.fromWire(_prefs.getString(_kProxyMode)),
    host: _prefs.getString(_kProxyHost) ?? '',
    port: _prefs.getInt(_kProxyPort) ?? 0,
  );

  Future<void> saveProxyConfig(ProxyConfig proxy) async {
    await _prefs.setString(_kProxyMode, proxy.mode.wire);
    await _prefs.setString(_kProxyHost, proxy.host.trim());
    await _prefs.setInt(_kProxyPort, proxy.port);
  }

  SearchEngineConfig loadSearchEngine() => SearchEngineConfig(
    mode: SearchEngineMode.fromWire(_prefs.getString(_kSearchEngineMode)),
    customTemplate: _prefs.getString(_kSearchEngineCustom) ?? '',
    customName: _prefs.getString(_kSearchEngineCustomName) ?? '',
    customIconPath: _prefs.getString(_kSearchEngineCustomIconPath) ?? '',
  );

  Future<void> saveSearchEngine(SearchEngineConfig config) async {
    await _prefs.setString(_kSearchEngineMode, config.mode.wire);
    await _prefs.setString(_kSearchEngineCustom, config.customTemplate.trim());
    await _prefs.setString(_kSearchEngineCustomName, config.customName.trim());
    await _prefs.setString(
      _kSearchEngineCustomIconPath,
      config.customIconPath.trim(),
    );
  }

  /// 自动检查应用更新，默认开启。
  bool loadAutoUpdateCheck() => _prefs.getBool(_kAutoUpdateCheck) ?? true;

  Future<void> saveAutoUpdateCheck(bool value) =>
      _prefs.setBool(_kAutoUpdateCheck, value);

  /// 用户选择「忽略此版本」时记录的 versionCode（0 表示未忽略）。
  int loadSkippedUpdateVersion() =>
      _prefs.getInt(_kSkippedUpdateVersion) ?? 0;

  Future<void> saveSkippedUpdateVersion(int versionCode) =>
      _prefs.setInt(_kSkippedUpdateVersion, versionCode);

  String _encodeRules(List<FilterRule> rules) =>
      jsonEncode(rules.map((r) => r.toMap()).toList());

  List<FilterRule> _decodeRules(String raw) {
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(FilterRule.fromMap)
        .toList();
  }
}
