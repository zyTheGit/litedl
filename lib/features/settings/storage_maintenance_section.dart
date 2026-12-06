import 'package:flutter/material.dart';

import 'package:litedl/features/settings/settings_group.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 设置页「浏览数据」分组：一键清除网页缓存与浏览记录（可选同步清除 Cookie 与登录态）。
class StorageMaintenanceSection extends StatefulWidget {
  const StorageMaintenanceSection({
    super.key,
    required this.historyCount,
    required this.onClear,
    this.onClearCookies,
  });

  final int historyCount;
  final Future<void> Function() onClear;
  final Future<void> Function()? onClearCookies;

  @override
  State<StorageMaintenanceSection> createState() =>
      _StorageMaintenanceSectionState();
}

class _StorageMaintenanceSectionState extends State<StorageMaintenanceSection> {
  bool _busy = false;

  Future<void> _confirmAndClear() async {
    final colors = context.appColors;
    final count = widget.historyCount;
    var clearCookies = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: colors.bgSurface,
          title: Text(
            '清除缓存与浏览记录？',
            style: AppTypography.title.copyWith(color: colors.textPrimary),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                count > 0
                    ? '将清除内置浏览器的网页缓存，并清空 $count 条浏览记录。已下载的视频不受影响。'
                    : '将清除内置浏览器的网页缓存。已下载的视频不受影响。',
                style: AppTypography.body.copyWith(color: colors.textMuted),
              ),
              if (widget.onClearCookies != null) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  key: const Key('clearCookiesCheckbox'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: clearCookies,
                  onChanged: (v) =>
                      setDialogState(() => clearCookies = v ?? false),
                  title: Text(
                    '同时清除网站 Cookie 与登录态',
                    style:
                        AppTypography.meta.copyWith(color: colors.textPrimary),
                  ),
                ),
              ],
            ],
          ),
          actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          actions: [
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                style: TextButton.styleFrom(
                  foregroundColor: colors.textPrimary,
                  backgroundColor: colors.bgSecondary,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(
                  '取消',
                  maxLines: 1,
                  softWrap: false,
                  style: AppTypography.metaSemiBold
                      .copyWith(color: colors.textPrimary),
                ),
              ),
            ),
            SizedBox(
              height: 44,
              child: FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  foregroundColor: colors.onAccent,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(
                  '清除',
                  maxLines: 1,
                  softWrap: false,
                  style: AppTypography.metaSemiBold
                      .copyWith(color: colors.onAccent),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await widget.onClear();
      if (clearCookies && widget.onClearCookies != null) {
        await widget.onClearCookies!();
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            clearCookies ? '已清除缓存、浏览记录与网站登录态' : '已清除网页缓存与浏览记录',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('清除失败，请稍后重试')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsGroupLabel('浏览数据'),
        SettingsGroupSurface(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '清除缓存与浏览记录',
                          style: AppTypography.bodyMedium
                              .copyWith(color: colors.textPrimary),
                        ),
                        Text(
                          '网页缓存 · 浏览记录 ${widget.historyCount} 条',
                          style: AppTypography.meta
                              .copyWith(color: colors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 44,
                    child: OutlinedButton(
                      key: const Key('clearBrowserDataBtn'),
                      onPressed: _busy ? null : _confirmAndClear,
                      style: OutlinedButton.styleFrom(
                        backgroundColor: colors.bgSecondary,
                        side: BorderSide(color: colors.borderHairline),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(
                        _busy ? '清除中…' : '清除',
                        maxLines: 1,
                        softWrap: false,
                        style: AppTypography.metaSemiBold
                            .copyWith(color: colors.textPrimary),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
