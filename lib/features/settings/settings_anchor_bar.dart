import 'package:flutter/material.dart';

import 'package:litedl/shared/theme/app_theme.dart';

/// 设置页四大板块标识，用于顶部锚点定位条与滚动联动。
enum SettingsSectionId {
  download('下载'),
  sniff('嗅探'),
  network('网络'),
  system('系统');

  const SettingsSectionId(this.label);

  final String label;
}

/// 设置页顶部常驻 4 等分定位条：下划线标签形态，区分于板块内部的分段控件。
class SettingsAnchorBar extends StatelessWidget {
  const SettingsAnchorBar({
    super.key,
    required this.activeSection,
    required this.onSelect,
  });

  final SettingsSectionId activeSection;
  final ValueChanged<SettingsSectionId> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border(bottom: BorderSide(color: colors.borderHairline)),
      ),
      child: Row(
        children: [
          for (final section in SettingsSectionId.values)
            Expanded(
              child: _AnchorItem(
                key: Key('settingsAnchor_${section.name}'),
                section: section,
                active: section == activeSection,
                onTap: () => onSelect(section),
              ),
            ),
        ],
      ),
    );
  }
}

class _AnchorItem extends StatelessWidget {
  const _AnchorItem({
    super.key,
    required this.section,
    required this.active,
    required this.onTap,
  });

  final SettingsSectionId section;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      selected: active,
      label: section.label,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(
                section.label,
                maxLines: 1,
                softWrap: false,
                style: (active
                        ? AppTypography.bodySemiBold
                        : AppTypography.bodyMedium)
                    .copyWith(
                  color: active ? colors.accent : colors.textMuted,
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 0,
                child: AnimatedContainer(
                  duration: disableAnimations
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  height: 2,
                  decoration: BoxDecoration(
                    color: active ? colors.accent : Colors.transparent,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(2),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
