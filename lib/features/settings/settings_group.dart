import 'package:flutter/material.dart';

import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';
import 'package:litedl/shared/widgets/app_toggle.dart';

/// 设置页板块容器：圆角 12px 单层外框 + 浅底集成顶栏（图标/标题/右侧动态摘要）+ 缩进 1px 分隔线。
class SettingsPanel extends StatelessWidget {
  const SettingsPanel({
    super.key,
    required this.icon,
    required this.title,
    this.summary,
    this.summaryKey,
    required this.children,
  });

  final AppIconKind icon;
  final String title;
  final String? summary;
  final Key? summaryKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final bodyChildren = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        bodyChildren.add(
          Divider(
            height: 1,
            thickness: 1,
            indent: 16,
            endIndent: 16,
            color: colors.borderHairline,
          ),
        );
      }
      bodyChildren.add(children[i]);
    }

    return Container(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.borderHairline),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PanelHeader(
              icon: icon,
              title: title,
              summary: summary,
              summaryKey: summaryKey,
            ),
            ...bodyChildren,
          ],
        ),
      ),
    );
  }
}

class _PanelHeader extends StatelessWidget {
  const _PanelHeader({
    required this.icon,
    required this.title,
    this.summary,
    this.summaryKey,
  });

  final AppIconKind icon;
  final String title;
  final String? summary;
  final Key? summaryKey;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final hasSummary = summary != null && summary!.isNotEmpty;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.bgSecondary,
        border: Border(bottom: BorderSide(color: colors.borderHairline)),
      ),
      child: Row(
        children: [
          AppIcon(icon, size: 16, color: colors.accent),
          const SizedBox(width: 8),
          Text(
            title,
            maxLines: 1,
            softWrap: false,
            style: AppTypography.bodySemiBold.copyWith(color: colors.textPrimary),
          ),
          if (hasSummary) ...[
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                summary!,
                key: summaryKey,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: AppTypography.tabular(
                  AppTypography.metaMedium.copyWith(color: colors.textMuted),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 设置页分组标题（`textMuted` 小字，20/8 的纵向节奏）。
class SettingsGroupLabel extends StatelessWidget {
  const SettingsGroupLabel(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Text(
        title,
        style: AppTypography.metaSemiBold.copyWith(color: colors.textMuted),
      ),
    );
  }
}

/// 设置页分组容器：`bgSurface` 底 + 上下 1px 发丝线（平面分组，不做卡片套卡片）。
class SettingsGroupSurface extends StatelessWidget {
  const SettingsGroupSurface({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border.symmetric(
          horizontal: BorderSide(color: colors.borderHairline),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

/// 标题 + 说明 + 紧凑开关的整行设置项。
class SettingsSwitchRow extends StatelessWidget {
  const SettingsSwitchRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.bodyMedium
                      .copyWith(color: colors.textPrimary),
                ),
                Text(
                  subtitle,
                  style: AppTypography.meta.copyWith(color: colors.textMuted),
                ),
              ],
            ),
          ),
          AppToggle(
            value: value,
            onChanged: onChanged,
            semanticLabel: title,
          ),
        ],
      ),
    );
  }
}
