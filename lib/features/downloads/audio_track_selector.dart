import 'package:flutter/material.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

class TaskSheetHeader extends StatelessWidget {
  const TaskSheetHeader({
    super.key,
    required this.title,
    required this.onClose,
  });

  final String title;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.borderHairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: AppTypography.title.copyWith(color: colors.textPrimary),
            ),
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            onPressed: onClose,
            icon: AppIcon(AppIconKind.close, size: 20, color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}

/// 音画分离流多音轨紧凑选择组（仅在候选音轨 >= 2 条时展示）。
class AudioTrackSelector extends StatelessWidget {
  const AudioTrackSelector({
    super.key,
    required this.tracks,
    required this.selectedUrl,
    required this.onSelect,
  });

  final List<AudioTrackOption> tracks;
  final String selectedUrl;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      key: const Key('audioTrackSelector'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '音轨',
          style: AppTypography.metaMedium.copyWith(color: colors.textMuted),
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: colors.bgCanvas,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.borderHairline),
          ),
          child: Column(
            children: [
              for (var i = 0; i < tracks.length; i++) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: colors.borderHairline),
                _AudioTrackRow(
                  key: Key('audioTrackOption_$i'),
                  track: tracks[i],
                  selected: tracks[i].url == selectedUrl,
                  onTap: () => onSelect(tracks[i].url),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _AudioTrackRow extends StatelessWidget {
  const _AudioTrackRow({
    super.key,
    required this.track,
    required this.selected,
    required this.onTap,
  });

  final AudioTrackOption track;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              _RadioDot(selected: selected),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  track.displayLabel,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
                ),
              ),
              if (track.isDefault)
                Text(
                  '默认',
                  style: AppTypography.meta.copyWith(color: colors.textMuted),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 音画分离流禁用 TS 直拼的简洁提示行。
class SeparateAudioFormatHint extends StatelessWidget {
  const SeparateAudioFormatHint({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      key: const Key('separateAudioTsHint'),
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        '音画分离流不支持 TS 直拼，请选择 MP4 或 MKV',
        style: AppTypography.meta.copyWith(color: colors.textMuted),
      ),
    );
  }
}

class TaskVariantOptionRow extends StatelessWidget {
  const TaskVariantOptionRow({
    super.key,
    required this.variant,
    required this.selected,
    required this.onTap,
  });

  final VideoVariant variant;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final bitrate = formatBitrate(variant.bandwidth);
    final sizeText = variant.estimatedBytes > 0 ? formatBytes(variant.estimatedBytes) : '';
    final detail = [bitrate, sizeText].where((s) => s.isNotEmpty).join(' · ');
    final title = variant.codecLabel != 'UNKNOWN' && variant.codecLabel.isNotEmpty
        ? '${variant.qualityLabel} · ${variant.codecLabel}'
        : variant.qualityLabel;

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              _RadioDot(selected: selected),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
                ),
              ),
              if (detail.isNotEmpty)
                Text(
                  detail,
                  style: AppTypography.tabular(
                    AppTypography.meta.copyWith(color: colors.textMuted),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RadioDot extends StatelessWidget {
  const _RadioDot({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? colors.accent : colors.textMuted,
          width: 2,
        ),
      ),
      alignment: Alignment.center,
      child: selected
          ? Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.accent,
              ),
            )
          : null,
    );
  }
}
