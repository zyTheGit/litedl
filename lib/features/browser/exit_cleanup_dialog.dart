import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

enum ExitCleanupAction { clearAndExit, exitOnly, cancel }

class ExitCleanupChoice {
  const ExitCleanupChoice({
    required this.action,
    required this.dontAskAgain,
  });

  final ExitCleanupAction action;
  final bool dontAskAgain;
}

/// 退出应用前检测存在嗅探历史或网页缓存时的清理提示弹框。
Future<ExitCleanupChoice> showExitCleanupDialog(
  BuildContext context, {
  required int historyCount,
  required int cacheBytes,
}) async {
  final result = await showDialog<ExitCleanupChoice>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _ExitCleanupDialog(
      historyCount: historyCount,
      cacheBytes: cacheBytes,
    ),
  );
  return result ??
      const ExitCleanupChoice(
        action: ExitCleanupAction.cancel,
        dontAskAgain: false,
      );
}

class _ExitCleanupDialog extends StatefulWidget {
  const _ExitCleanupDialog({
    required this.historyCount,
    required this.cacheBytes,
  });

  final int historyCount;
  final int cacheBytes;

  @override
  State<_ExitCleanupDialog> createState() => _ExitCleanupDialogState();
}

class _ExitCleanupDialogState extends State<_ExitCleanupDialog> {
  bool _dontAskAgain = false;

  String _summaryText() {
    final parts = <String>[
      if (widget.historyCount > 0) '${widget.historyCount} 条嗅探浏览记录',
      if (widget.cacheBytes > 0) '${formatBytes(widget.cacheBytes)} 网页缓存',
    ];
    if (parts.isEmpty) {
      return '当前存在网页缓存数据，退出前是否一并清理（含 Cookie 与登录态）？已下载的视频不受影响。';
    }
    return '当前存在 ${parts.join('与 ')}，退出前是否一并清理（含 Cookie 与登录态）？已下载的视频不受影响。';
  }

  void _finish(ExitCleanupAction action) {
    Navigator.of(context).pop(
      ExitCleanupChoice(action: action, dontAskAgain: _dontAskAgain),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return AlertDialog(
      backgroundColor: colors.bgSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.borderHairline),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      actionsPadding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      title: Row(
        children: [
          AppIcon(AppIconKind.globe, size: 20, color: colors.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '退出前清理浏览数据？',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.title.copyWith(color: colors.textPrimary),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _summaryText(),
            style: AppTypography.body.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            key: const Key('exitDontRemindCheckbox'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _dontAskAgain,
            onChanged: (v) => setState(() => _dontAskAgain = v ?? false),
            title: Text(
              '下次不再提示',
              style: AppTypography.meta.copyWith(color: colors.textPrimary),
            ),
          ),
        ],
      ),
      actions: [
        SizedBox(
          height: 44,
          child: TextButton(
            key: const Key('exitCancelBtn'),
            onPressed: () => _finish(ExitCleanupAction.cancel),
            style: TextButton.styleFrom(
              foregroundColor: colors.textPrimary,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              '取消',
              maxLines: 1,
              softWrap: false,
              style:
                  AppTypography.metaSemiBold.copyWith(color: colors.textMuted),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: OutlinedButton(
            key: const Key('exitDirectBtn'),
            onPressed: () => _finish(ExitCleanupAction.exitOnly),
            style: OutlinedButton.styleFrom(
              backgroundColor: colors.bgSecondary,
              side: BorderSide(color: colors.borderHairline),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              '直接退出',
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
            key: const Key('exitClearAndExitBtn'),
            onPressed: () => _finish(ExitCleanupAction.clearAndExit),
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              foregroundColor: colors.onAccent,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              '清理并退出',
              maxLines: 1,
              softWrap: false,
              style:
                  AppTypography.metaSemiBold.copyWith(color: colors.onAccent),
            ),
          ),
        ),
      ],
    );
  }
}
