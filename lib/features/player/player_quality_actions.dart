import 'package:flutter/material.dart';
import 'package:litedl/features/player/player_playback_controller.dart';
import 'package:litedl/features/player/player_quality_menu.dart';

Future<void> showQualitySelection(
  BuildContext context,
  PlayerPlaybackController controller,
) async {
  if (!controller.hasQualityOptions) return;
  final selected = await showPlayerQualityMenu(
    context,
    options: controller.qualityOptions,
    selectedIndex: controller.qualityIndex,
    pinned: controller.qualityPinned,
  );
  if (!context.mounted) return;
  if (selected == kResumeAutoQuality) {
    await controller.resumeAuto();
  } else if (selected != null) {
    await controller.selectQuality(selected);
  }
}
