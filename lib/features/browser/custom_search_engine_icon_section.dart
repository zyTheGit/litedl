import 'dart:io';

import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 自定义搜索引擎图标设置区：预览、上传/更换与恢复默认。
class CustomSearchEngineIconSection extends StatelessWidget {
  const CustomSearchEngineIconSection({
    super.key,
    required this.iconPath,
    required this.picking,
    required this.error,
    required this.onPick,
    required this.onReset,
  });

  final String iconPath;
  final bool picking;
  final String? error;
  final VoidCallback onPick;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _IconPreview(path: iconPath, colors: colors),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _UploadButton(
                hasIcon: iconPath.isNotEmpty,
                picking: picking,
                onPick: onPick,
              ),
              if (iconPath.isNotEmpty) _ResetButton(onReset: onReset),
              Text(
                '未上传时使用默认图标',
                maxLines: 1,
                softWrap: false,
                style: AppTypography.meta.copyWith(color: colors.textMuted),
              ),
              if (error != null) ...[
                const SizedBox(height: 4),
                Text(
                  error!,
                  key: const Key('customEngineIconError'),
                  style: AppTypography.meta.copyWith(color: colors.statusError),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _UploadButton extends StatelessWidget {
  const _UploadButton({
    required this.hasIcon,
    required this.picking,
    required this.onPick,
  });

  final bool hasIcon;
  final bool picking;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SizedBox(
      height: 44,
      child: OutlinedButton(
        key: const Key('pickCustomEngineIconBtn'),
        onPressed: picking ? null : onPick,
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.bgSecondary,
          side: BorderSide(color: colors.borderHairline),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(AppIconKind.plus, size: 16, color: colors.textPrimary),
            const SizedBox(width: 6),
            Text(
              picking ? '选择中…' : (hasIcon ? '更换图标' : '上传图标'),
              maxLines: 1,
              softWrap: false,
              style: AppTypography.metaSemiBold.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResetButton extends StatelessWidget {
  const _ResetButton({required this.onReset});

  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SizedBox(
      height: 44,
      child: TextButton(
        key: const Key('resetCustomEngineIconBtn'),
        onPressed: onReset,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        child: Text(
          '恢复默认图标',
          maxLines: 1,
          softWrap: false,
          style: AppTypography.meta.copyWith(color: colors.textMuted),
        ),
      ),
    );
  }
}

class _IconPreview extends StatelessWidget {
  const _IconPreview({required this.path, required this.colors});

  final String path;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final hasImage = path.trim().isNotEmpty && File(path.trim()).existsSync();
    return Container(
      key: const Key('customEngineIconPreview'),
      width: 64,
      height: 64,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.bgSecondary,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.borderHairline),
      ),
      child: hasImage
          ? ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.file(
                File(path.trim()),
                key: const Key('customEngineIconImage'),
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => AppIcon(
                  AppIconKind.globe,
                  key: const Key('customEngineDefaultIcon'),
                  size: 28,
                  color: colors.textPrimary,
                ),
              ),
            )
          : AppIcon(
              AppIconKind.globe,
              key: const Key('customEngineDefaultIcon'),
              size: 28,
              color: colors.textPrimary,
            ),
    );
  }
}
