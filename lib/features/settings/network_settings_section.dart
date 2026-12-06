import 'package:flutter/material.dart';

import 'package:litedl/core/models/proxy_config.dart';
import 'package:litedl/features/settings/proxy_settings_section.dart';
import 'package:litedl/features/settings/settings_group.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 设置页「网络」板块：仅 Wi-Fi 下载、应用内出口代理与防 WebRTC 泄露 IP。
class NetworkSettingsSection extends StatelessWidget {
  const NetworkSettingsSection({
    super.key,
    required this.wifiOnly,
    required this.onWifiOnlyChanged,
    required this.proxyConfig,
    required this.onApplyProxy,
    required this.blockWebRtc,
    required this.onBlockWebRtcChanged,
  });

  final bool wifiOnly;
  final ValueChanged<bool> onWifiOnlyChanged;
  final ProxyConfig proxyConfig;
  final Future<void> Function(ProxyConfig next) onApplyProxy;
  final bool blockWebRtc;
  final ValueChanged<bool> onBlockWebRtcChanged;

  String get _summary {
    final proxyText = switch (proxyConfig.mode) {
      ProxyMode.none => '直连',
      ProxyMode.http => 'HTTP',
      ProxyMode.socks5 => 'SOCKS5',
    };
    return wifiOnly ? '$proxyText · 仅 Wi-Fi' : proxyText;
  }

  @override
  Widget build(BuildContext context) {
    return SettingsPanel(
      key: const Key('settingsPanelNetwork'),
      icon: AppIconKind.network,
      title: '网络',
      summary: _summary,
      summaryKey: const Key('summaryNetwork'),
      children: [
        SettingsSwitchRow(
          title: '仅在 Wi-Fi 下下载',
          subtitle: '移动网络时自动暂停排队',
          value: wifiOnly,
          onChanged: onWifiOnlyChanged,
        ),
        ProxySettingsSection(
          proxyConfig: proxyConfig,
          onApply: onApplyProxy,
        ),
        SettingsSwitchRow(
          title: '防 WebRTC 泄露 IP',
          subtitle: '禁用网页 WebRTC 连接，防止代理下泄露真实 IP（新开页面生效）',
          value: blockWebRtc,
          onChanged: onBlockWebRtcChanged,
        ),
      ],
    );
  }
}
