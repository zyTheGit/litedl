import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/proxy_config.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/browser_web_settings.dart';
import 'package:litedl/features/browser/webrtc_guard_script.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/settings/browser_settings_section.dart';
import 'package:litedl/features/settings/proxy_settings_section.dart';
import 'package:litedl/features/settings/storage_maintenance_section.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_toggle.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('ProxyConfig validation and WebView URL formatting', () {
    const direct = ProxyConfig();
    expect(direct.isActive, isFalse);
    expect(direct.validate(), isNull);

    const invalidHost = ProxyConfig(mode: ProxyMode.http, host: ' ', port: 7890);
    expect(invalidHost.validate(), isNotNull);

    const invalidPort = ProxyConfig(mode: ProxyMode.socks5, host: '127.0.0.1', port: 70000);
    expect(invalidPort.validate(), isNotNull);

    const validHttp = ProxyConfig(mode: ProxyMode.http, host: '127.0.0.1', port: 7890);
    expect(validHttp.isActive, isTrue);
    expect(validHttp.validate(), isNull);
    expect(validHttp.webViewProxyUrl, 'http://127.0.0.1:7890');

    const validSocks = ProxyConfig(mode: ProxyMode.socks5, host: '10.0.0.2', port: 1080);
    expect(validSocks.webViewProxyUrl, 'socks://10.0.0.2:1080');
  });

  test('AppSettingsStore persists blockWebRtc (default true) and ProxyConfig', () async {
    final store = await AppSettingsStore.create();
    expect(store.loadBlockWebRtc(), isTrue);
    expect(store.loadProxyConfig(), const ProxyConfig());

    await store.saveBlockWebRtc(false);
    const savedProxy = ProxyConfig(mode: ProxyMode.socks5, host: '127.0.0.1', port: 10808);
    await store.saveProxyConfig(savedProxy);

    final reloaded = await AppSettingsStore.create();
    expect(reloaded.loadBlockWebRtc(), isFalse);
    expect(reloaded.loadProxyConfig(), savedProxy);
  });

  test('buildBrowserSettings enforces WebView file/geolocation/safeBrowsing hardening', () {
    final settings = buildBrowserSettings(isDark: false);
    expect(settings.allowFileAccess, isFalse);
    expect(settings.allowContentAccess, isFalse);
    expect(settings.allowFileAccessFromFileURLs, isFalse);
    expect(settings.allowUniversalAccessFromFileURLs, isFalse);
    expect(settings.geolocationEnabled, isFalse);
    expect(settings.safeBrowsingEnabled, isTrue);
    expect(WebRtcGuardScript.source, contains('RTCPeerConnection'));
  });

  testWidgets('StorageMaintenanceSection optional Cookie cleanup respects checkbox', (tester) async {
    var clearCalls = 0;
    var cookieCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: StorageMaintenanceSection(
            historyCount: 2,
            loadCacheBytes: () async => 0,
            onClear: () async => clearCalls++,
            onClearCookies: () async => cookieCalls++,
          ),
        ),
      ),
    );

    // 1. Default unchecked → clears cache/history only, keeps cookies.
    await tester.tap(find.byKey(const Key('clearBrowserDataBtn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('clearCookiesCheckbox')), findsOneWidget);
    await tester.tap(find.text('清除').last);
    await tester.pumpAndSettle();
    expect(clearCalls, 1);
    expect(cookieCalls, 0);

    // 2. Checked → clears both cache/history AND cookies/site data.
    await tester.tap(find.byKey(const Key('clearBrowserDataBtn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('clearCookiesCheckbox')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除').last);
    await tester.pumpAndSettle();
    expect(clearCalls, 2);
    expect(cookieCalls, 1);
  });

  testWidgets('ProxySettingsSection validates input and applies valid HTTP/SOCKS5 config', (tester) async {
    ProxyConfig? applied;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: ProxySettingsSection(
            proxyConfig: const ProxyConfig(),
            onApply: (next) async => applied = next,
          ),
        ),
      ),
    );

    await tester.tap(find.text('HTTP'));
    await tester.pumpAndSettle();

    // Missing host/port shows validation error and does not invoke onApply.
    await tester.tap(find.byKey(const Key('applyProxyBtn')));
    await tester.pumpAndSettle();
    expect(applied, isNull);
    expect(find.textContaining('请输入有效代理地址'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('proxyHostInput')), '127.0.0.1');
    await tester.enterText(find.byKey(const Key('proxyPortInput')), '7890');
    await tester.tap(find.byKey(const Key('applyProxyBtn')));
    await tester.pumpAndSettle();

    expect(
      applied,
      const ProxyConfig(mode: ProxyMode.http, host: '127.0.0.1', port: 7890),
    );
  });

  testWidgets('BrowserSettingsSection toggles WebRTC guard and syncs DownloadsController', (tester) async {
    final store = await AppSettingsStore.create();
    final gateway = FakeDownloadEngineGateway();
    ProxyConfig? bridgedProxy;
    final controller = DownloadsController(
      gateway: gateway,
      settingsStore: store,
      proxyApplier: (cfg) async => bridgedProxy = cfg,
    );
    await controller.init();
    expect(controller.blockWebRtc, isTrue);
    expect(bridgedProxy, const ProxyConfig());

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: AnimatedBuilder(
            animation: controller,
            builder: (_, _) => BrowserSettingsSection(
              confirmCrossSiteNavigation: controller.confirmCrossSiteNavigation,
              onConfirmChanged: controller.setConfirmCrossSiteNavigation,
              blockWebRtc: controller.blockWebRtc,
              onBlockWebRtcChanged: controller.setBlockWebRtc,
            ),
          ),
        ),
      ),
    );

    expect(find.text('防 WebRTC 泄露 IP'), findsOneWidget);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is AppToggle && w.semanticLabel == '防 WebRTC 泄露 IP',
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.blockWebRtc, isFalse);

    const nextProxy = ProxyConfig(mode: ProxyMode.socks5, host: '127.0.0.1', port: 1080);
    await controller.updateProxyConfig(nextProxy);
    expect(bridgedProxy, nextProxy);
  });
}
