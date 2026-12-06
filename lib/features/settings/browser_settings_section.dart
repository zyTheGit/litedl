import 'package:flutter/material.dart';

import 'package:litedl/features/settings/settings_group.dart';

/// 设置页「嗅探浏览器」分组：跨站跳转确认与防 WebRTC 泄露 IP。
class BrowserSettingsSection extends StatelessWidget {
  const BrowserSettingsSection({
    super.key,
    required this.confirmCrossSiteNavigation,
    required this.onConfirmChanged,
    this.blockWebRtc = true,
    this.onBlockWebRtcChanged,
  });

  final bool confirmCrossSiteNavigation;
  final ValueChanged<bool> onConfirmChanged;
  final bool blockWebRtc;
  final ValueChanged<bool>? onBlockWebRtcChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsGroupLabel('嗅探浏览器'),
        SettingsGroupSurface(
          children: [
            SettingsSwitchRow(
              title: '跨站跳转二次确认',
              subtitle: '跳转域名与当前页面不一致时先询问；关闭后直接跳转',
              value: confirmCrossSiteNavigation,
              onChanged: onConfirmChanged,
            ),
            if (onBlockWebRtcChanged != null) ...[
              Divider(height: 1, color: Theme.of(context).dividerColor),
              SettingsSwitchRow(
                title: '防 WebRTC 泄露 IP',
                subtitle: '禁用网页 WebRTC 连接，防止代理下泄露真实 IP（新开页面生效）',
                value: blockWebRtc,
                onChanged: onBlockWebRtcChanged!,
              ),
            ],
          ],
        ),
      ],
    );
  }
}
