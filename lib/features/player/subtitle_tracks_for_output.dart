import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';

List<SubtitleTrackOption> subtitleTracksForOutput(
  DownloadsController? controller,
  String outputPath,
) {
  if (controller == null) return const [];
  for (final task in controller.tasks) {
    if (task.outputPath != outputPath) continue;
    for (final variant in task.variants) {
      if (variant.url == task.selectedVariantUrl && variant.subtitleTracks.isNotEmpty) {
        return variant.subtitleTracks;
      }
    }
    return task.variants
        .expand((variant) => variant.subtitleTracks)
        .toSet()
        .toList();
  }
  return const [];
}

String codecForOutput(DownloadsController? controller, String outputPath) {
  if (controller == null) return '未知';
  for (final task in controller.tasks) {
    if (task.outputPath == outputPath) return task.codecLabel;
  }
  return '未知';
}
