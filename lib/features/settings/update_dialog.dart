import 'package:flutter/material.dart';
import 'package:litedl/core/models/update_manifest.dart';
import 'package:litedl/features/settings/update_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 弹出更新提醒 / 升级进度弹窗。必须由「稍后 / 忽略此版本 / 关闭」按钮关闭。
Future<void> showUpdateDialog(BuildContext context, UpdateController controller) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => UpdateDialog(controller: controller),
  );
}

class UpdateDialog extends StatelessWidget {
  const UpdateDialog({super.key, required this.controller});

  final UpdateController controller;

  Future<void> _install(BuildContext context) async {
    final ok = await controller.install();
    if (ok && context.mounted) Navigator.of(context).pop();
  }

  Future<void> _skip(BuildContext context) async {
    await controller.skipThisVersion();
    if (context.mounted) Navigator.of(context).pop();
  }

  void _later(BuildContext context) {
    controller.dismissForNow();
    Navigator.of(context).pop();
  }

  List<Widget> _buildActions(BuildContext context) {
    switch (controller.phase) {
      case UpdatePhase.downloading:
        return [
          _DialogAction(
            key: const Key('updateHideBtn'),
            label: '收起',
            onTap: () => _later(context),
          ),
        ];
      case UpdatePhase.readyToInstall:
        return [
          _DialogAction(
            key: const Key('updateLaterBtn'),
            label: '稍后',
            onTap: () => _later(context),
          ),
          _DialogAction(
            key: const Key('updateInstallBtn'),
            label: '安装',
            primary: true,
            onTap: () => _install(context),
          ),
        ];
      case UpdatePhase.failed:
        return [
          _DialogAction(
            key: const Key('updateCloseBtn'),
            label: '关闭',
            onTap: () => _later(context),
          ),
          _DialogAction(
            key: const Key('updateRetryBtn'),
            label: '重试',
            primary: true,
            onTap: () => controller.retry(),
          ),
        ];
      case UpdatePhase.idle:
      case UpdatePhase.checking:
      case UpdatePhase.upToDate:
      case UpdatePhase.available:
        return [
          _DialogAction(
            key: const Key('updateSkipBtn'),
            label: '忽略此版本',
            onTap: () => _skip(context),
          ),
          _DialogAction(
            key: const Key('updateLaterBtn'),
            label: '稍后',
            onTap: () => _later(context),
          ),
          _DialogAction(
            key: const Key('updateUpgradeBtn'),
            label: '立即升级',
            primary: true,
            onTap: () => controller.startDownload(),
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final manifest = controller.manifest;
        if (manifest == null) return const SizedBox.shrink();
        return AlertDialog(
          key: const Key('updateDialog'),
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
              AppIcon(AppIconKind.download, size: 20, color: colors.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '发现新版本 v${manifest.versionName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.title.copyWith(color: colors.textPrimary),
                ),
              ),
            ],
          ),
          content: _DialogContent(controller: controller, manifest: manifest),
          actions: _buildActions(context),
        );
      },
    );
  }
}

class _DialogContent extends StatelessWidget {
  const _DialogContent({required this.controller, required this.manifest});

  final UpdateController controller;
  final UpdateManifest manifest;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (manifest.changelog.isNotEmpty) ...[
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200),
            child: SingleChildScrollView(
              child: Text(
                manifest.changelog,
                key: const Key('updateChangelog'),
                style: AppTypography.bodyMedium
                    .copyWith(color: colors.textPrimary, height: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        _StatusArea(controller: controller),
      ],
    );
  }
}

class _StatusArea extends StatelessWidget {
  const _StatusArea({required this.controller});

  final UpdateController controller;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final phase = controller.phase;
    if (phase == UpdatePhase.downloading) {
      return _DownloadStatus(controller: controller);
    }
    final children = <Widget>[];
    if (phase == UpdatePhase.readyToInstall) {
      children.add(
        Text(
          '安装包已下载并通过完整性校验，点击「安装」后按系统提示确认升级。',
          key: const Key('updateReadyHint'),
          style: AppTypography.meta.copyWith(color: colors.textMuted),
        ),
      );
    } else if (phase == UpdatePhase.available && controller.totalBytes > 0) {
      children.add(
        Text(
          '安装包约 ${formatBytes(controller.totalBytes)}',
          style: AppTypography.meta.copyWith(color: colors.textMuted),
        ),
      );
    }
    final error = controller.errorMessage;
    if (error != null && error.isNotEmpty) {
      if (children.isNotEmpty) children.add(const SizedBox(height: 6));
      children.add(
        Text(
          error,
          key: const Key('updateErrorText'),
          style: AppTypography.meta.copyWith(color: colors.statusError),
        ),
      );
    }
    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

class _DownloadStatus extends StatelessWidget {
  const _DownloadStatus({required this.controller});

  final UpdateController controller;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final progress = controller.downloadProgress;
    final percent = progress == null ? null : (progress * 100).round();
    final label = controller.totalBytes > 0
        ? '下载中 ${percent ?? 0}%（${formatBytes(controller.downloadedBytes)} / ${formatBytes(controller.totalBytes)}）'
        : '下载中 ${formatBytes(controller.downloadedBytes)}';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            key: const Key('updateProgressBar'),
            value: progress,
            minHeight: 4,
            color: colors.statusDownloading,
            backgroundColor: colors.bgSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          key: const Key('updateProgressLabel'),
          style: AppTypography.tabular(
            AppTypography.meta.copyWith(color: colors.textMuted),
          ),
        ),
      ],
    );
  }
}

class _DialogAction extends StatelessWidget {
  const _DialogAction({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = Text(
      label,
      maxLines: 1,
      softWrap: false,
      style: AppTypography.metaSemiBold
          .copyWith(color: primary ? colors.onAccent : colors.textPrimary),
    );
    if (primary) {
      return SizedBox(
        height: 44,
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: colors.accent,
            foregroundColor: colors.onAccent,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: text,
        ),
      );
    }
    return SizedBox(
      height: 44,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: colors.textPrimary,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: text,
      ),
    );
  }
}
