import 'package:flutter/material.dart';

import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_toggle.dart';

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
