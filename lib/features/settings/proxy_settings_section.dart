import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:litedl/core/models/proxy_config.dart';
import 'package:litedl/features/settings/settings_group.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/segmented_control.dart';

/// 设置页「应用内代理」分组：支持直连 / HTTP / SOCKS5，统一作用于嗅探浏览器、下载引擎与在线预览。
class ProxySettingsSection extends StatefulWidget {
  const ProxySettingsSection({
    super.key,
    required this.proxyConfig,
    required this.onApply,
  });

  final ProxyConfig proxyConfig;
  final Future<void> Function(ProxyConfig next) onApply;

  @override
  State<ProxySettingsSection> createState() => _ProxySettingsSectionState();
}

class _ProxySettingsSectionState extends State<ProxySettingsSection> {
  late ProxyMode _mode;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _mode = widget.proxyConfig.mode;
    _hostCtrl = TextEditingController(text: widget.proxyConfig.host);
    _portCtrl = TextEditingController(
      text: widget.proxyConfig.port > 0 ? '${widget.proxyConfig.port}' : '',
    );
  }

  @override
  void didUpdateWidget(covariant ProxySettingsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.proxyConfig != widget.proxyConfig) {
      _mode = widget.proxyConfig.mode;
      _hostCtrl.text = widget.proxyConfig.host;
      _portCtrl.text =
          widget.proxyConfig.port > 0 ? '${widget.proxyConfig.port}' : '';
      _errorText = null;
    }
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  void _showNotice(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _onModeChanged(ProxyMode next) async {
    setState(() {
      _mode = next;
      _errorText = null;
    });
    if (next == ProxyMode.none) {
      await widget.onApply(
        ProxyConfig(
          mode: ProxyMode.none,
          host: _hostCtrl.text.trim(),
          port: int.tryParse(_portCtrl.text.trim()) ?? 0,
        ),
      );
      _showNotice('已切换为直连');
    }
  }

  Future<void> _apply() async {
    final port = int.tryParse(_portCtrl.text.trim()) ?? 0;
    final candidate = ProxyConfig(
      mode: _mode,
      host: _hostCtrl.text.trim(),
      port: port,
    );
    final err = candidate.validate();
    if (err != null) {
      setState(() => _errorText = err);
      return;
    }
    setState(() => _errorText = null);
    await widget.onApply(candidate);
    _showNotice('已应用代理：${candidate.summaryLabel}');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsGroupLabel('应用内代理'),
        SettingsGroupSurface(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '网络出口代理',
                          style: AppTypography.bodyMedium
                              .copyWith(color: colors.textPrimary),
                        ),
                      ),
                      Text(
                        widget.proxyConfig.summaryLabel,
                        key: const Key('proxySummaryLabel'),
                        style: AppTypography.tabular(
                          AppTypography.metaSemiBold
                              .copyWith(color: colors.accent),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '统一作用于嗅探网页、下载引擎与在线预览；切换后自动清空旧连接',
                    style: AppTypography.meta.copyWith(color: colors.textMuted),
                  ),
                  const SizedBox(height: 10),
                  SegmentedControl<ProxyMode>(
                    value: _mode,
                    onChanged: _onModeChanged,
                    options: const [
                      SegmentOption(value: ProxyMode.none, label: '直连'),
                      SegmentOption(value: ProxyMode.http, label: 'HTTP'),
                      SegmentOption(value: ProxyMode.socks5, label: 'SOCKS5'),
                    ],
                  ),
                  if (_mode != ProxyMode.none) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            key: const Key('proxyHostInput'),
                            controller: _hostCtrl,
                            style: AppTypography.body
                                .copyWith(color: colors.textPrimary),
                            decoration: _inputDecoration(
                              colors,
                              '代理主机（如 127.0.0.1）',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            key: const Key('proxyPortInput'),
                            controller: _portCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            style: AppTypography.tabular(
                              AppTypography.body
                                  .copyWith(color: colors.textPrimary),
                            ),
                            decoration: _inputDecoration(colors, '端口'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 44,
                          child: OutlinedButton(
                            key: const Key('applyProxyBtn'),
                            onPressed: _apply,
                            style: OutlinedButton.styleFrom(
                              backgroundColor: colors.bgSecondary,
                              side: BorderSide(color: colors.borderHairline),
                              shape: const RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.all(Radius.circular(10)),
                              ),
                            ),
                            child: Text(
                              '应用',
                              maxLines: 1,
                              softWrap: false,
                              style: AppTypography.metaSemiBold
                                  .copyWith(color: colors.textPrimary),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_errorText != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _errorText!,
                        style: AppTypography.meta
                            .copyWith(color: colors.statusError),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  InputDecoration _inputDecoration(AppColors colors, String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: AppTypography.meta.copyWith(color: colors.textMuted),
      filled: true,
      fillColor: colors.bgSecondary,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: colors.borderHairline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: colors.borderHairline),
      ),
    );
  }
}
