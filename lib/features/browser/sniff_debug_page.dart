import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 调试流水条目类型（决定列表中的纯文字标签与配色，不用装饰性徽章）。
enum SniffDebugKind {
  nativeHit('拦截命中'),
  nativeSkip('未命中'),
  jsHit('JS 命中'),
  jsSkip('JS 丢弃'),
  console('控制台'),
  system('系统');

  const SniffDebugKind(this.label);
  final String label;

  bool get isHit => this == nativeHit || this == jsHit;
}

@immutable
class SniffDebugEntry {
  const SniffDebugEntry({
    required this.kind,
    required this.message,
    required this.at,
    this.detail,
  });

  final SniffDebugKind kind;
  final String message;
  final DateTime at;
  final String? detail;

  String get clock {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
  }
}

/// 嗅探调试流水缓冲（环形上限 [maxEntries]）：纯 Dart、无框架依赖，便于单测。
class SniffDebugLog extends ChangeNotifier {
  static const int maxEntries = 300;

  final List<SniffDebugEntry> _entries = [];

  List<SniffDebugEntry> get entries => List.unmodifiable(_entries);
  int get length => _entries.length;

  void add(SniffDebugKind kind, String message, [String? detail]) {
    _entries.add(
      SniffDebugEntry(
        kind: kind,
        message: message,
        at: DateTime.now(),
        detail: (detail == null || detail.isEmpty) ? null : detail,
      ),
    );
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
    notifyListeners();
  }

  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    notifyListeners();
  }
}

/// 手动打开的「嗅探诊断」页：查看当前 UA/URL、双层嗅探流水与 WebView 控制台输出，
/// 并可在此开启 Android WebView 远程调试（PC Chrome → chrome://inspect）。
class SniffDebugPage extends StatefulWidget {
  const SniffDebugPage({
    super.key,
    required this.log,
    required this.sniff,
    required this.currentUrl,
    required this.uaLabel,
    this.uaValue,
    this.web,
  });

  final SniffDebugLog log;
  final SniffController sniff;
  final String currentUrl;
  final String uaLabel;
  final String? uaValue;
  final InAppWebViewController? web;

  @override
  State<SniffDebugPage> createState() => _SniffDebugPageState();
}

class _SniffDebugPageState extends State<SniffDebugPage> {
  bool _remoteDebug = false;
  bool _remoteDebugBusy = false;
  String? _remoteDebugError;

  Future<void> _setRemoteDebug(bool value) async {
    setState(() {
      _remoteDebugBusy = true;
      _remoteDebugError = null;
    });
    try {
      await InAppWebViewController.setWebContentsDebuggingEnabled(value);
      if (!mounted) return;
      setState(() {
        _remoteDebug = value;
        widget.log.add(
          SniffDebugKind.system,
          value ? 'WebView 远程调试已开启' : 'WebView 远程调试已关闭',
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _remoteDebugError = '$e');
    } finally {
      if (mounted) setState(() => _remoteDebugBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.bgCanvas,
      appBar: AppBar(
        backgroundColor: colors.bgSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).pop(),
          icon: AppIcon(AppIconKind.back, size: 20, color: colors.textPrimary),
        ),
        title: Text(
          '嗅探诊断',
          maxLines: 1,
          softWrap: false,
          style: AppTypography.title.copyWith(color: colors.textPrimary),
        ),
        actions: [
          TextButton(
            onPressed: () {
              final text = widget.log.entries
                  .map((e) => e.detail == null ? e.message : '${e.message} | ${e.detail}')
                  .join('\n');
              Clipboard.setData(ClipboardData(text: text));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('已复制诊断流水')),
              );
            },
            child: Text('复制', style: AppTypography.metaSemiBold.copyWith(color: colors.accent)),
          ),
          IconButton(
            tooltip: '清空流水',
            onPressed: widget.log.clear,
            icon: AppIcon(AppIconKind.trash, size: 20, color: colors.textMuted),
          ),
          const SizedBox(width: 4),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: colors.borderHairline),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildStatus(colors),
          Container(height: 1, color: colors.borderHairline),
          _buildLogHeader(colors),
          Expanded(
            child: ListenableBuilder(
              listenable: widget.log,
              builder: (context, _) {
                final rows = widget.log.entries.reversed.toList(growable: false);
                if (rows.isEmpty) {
                  return _buildEmpty(colors);
                }
                return ListView.separated(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: colors.borderHairline),
                  itemBuilder: (context, index) =>
                      _LogRow(entry: rows[index], colors: colors),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 状态区

  Widget _buildStatus(AppColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _InfoRow(colors: colors, label: '当前页面', value: widget.currentUrl),
          const SizedBox(height: 8),
          _InfoRow(
            colors: colors,
            label: 'UA 模式',
            value: widget.uaLabel,
            detail: widget.uaValue,
          ),
          const SizedBox(height: 8),
          ListenableBuilder(
            listenable: widget.sniff,
            builder: (context, _) => _InfoRow(
              colors: colors,
              label: '嗅探候选',
              value: '${widget.sniff.visibleItems.length} 条可见 / '
                  '${widget.sniff.filteredOutCount} 条被过滤',
            ),
          ),
          if (Platform.isAndroid) ...[
            const SizedBox(height: 4),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _remoteDebug,
              onChanged: _remoteDebugBusy ? null : _setRemoteDebug,
              activeThumbColor: colors.accent,
              title: Text(
                '开启 WebView 远程调试',
                style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
              ),
              subtitle: Text(
                'USB 连接电脑后，在 PC Chrome 打开 chrome://inspect 调试当前网页',
                style: AppTypography.meta.copyWith(color: colors.textMuted),
              ),
            ),
            if (_remoteDebugError != null)
              Text(
                '开启失败：$_remoteDebugError',
                style: AppTypography.meta.copyWith(color: colors.statusError),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildLogHeader(AppColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: ListenableBuilder(
        listenable: widget.log,
        builder: (context, _) => Row(
          children: [
            Text(
              '拦截流水',
              maxLines: 1,
              softWrap: false,
              style: AppTypography.metaSemiBold.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(width: 8),
            Text(
              '${widget.log.length} 条（上限 ${SniffDebugLog.maxEntries}）',
              maxLines: 1,
              softWrap: false,
              style: AppTypography.meta.copyWith(color: colors.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty(AppColors colors) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Text(
          '暂无流水。在嗅探页加载目标网页后，此处会记录原生拦截、JS Hook 上报与控制台输出。',
          textAlign: TextAlign.center,
          style: AppTypography.meta.copyWith(color: colors.textMuted),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.colors,
    required this.label,
    required this.value,
    this.detail,
  });

  final AppColors colors;
  final String label;
  final String value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 68,
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: AppTypography.meta.copyWith(color: colors.textMuted),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.metaMedium.copyWith(color: colors.textPrimary),
              ),
              if (detail != null)
                Text(
                  detail!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.meta.copyWith(color: colors.textMuted),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.entry, required this.colors});

  final SniffDebugEntry entry;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final color = switch (entry.kind) {
      SniffDebugKind.nativeHit || SniffDebugKind.jsHit => colors.accent,
      SniffDebugKind.console => colors.statusPaused,
      _ => colors.textMuted,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(
              entry.clock,
              maxLines: 1,
              softWrap: false,
              style: AppTypography.meta.copyWith(color: colors.textMuted),
            ),
          ),
          SizedBox(
            width: 64,
            child: Text(
              entry.kind.label,
              maxLines: 1,
              softWrap: false,
              style: AppTypography.metaMedium.copyWith(color: color),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.meta.copyWith(
                    color: entry.kind.isHit ? colors.textPrimary : colors.textMuted,
                  ),
                ),
                if (entry.detail != null)
                  Text(
                    entry.detail!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.meta.copyWith(color: colors.textMuted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
