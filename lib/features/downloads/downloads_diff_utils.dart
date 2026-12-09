import 'package:litedl/core/models/download_models.dart';

/// 集合与任务列表快照相等判断，供 [DownloadsController] 避免无效 UI 通知。
bool stringSetEquals(Set<String> a, Set<String> b) {
  if (a.length != b.length) return false;
  return a.containsAll(b);
}

bool taskListsEqual(List<DownloadTask> a, List<DownloadTask> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final x = a[i];
    final y = b[i];
    if (x.id != y.id ||
        x.name != y.name ||
        x.status != y.status ||
        x.queueOrder != y.queueOrder ||
        x.selectedVariantUrl != y.selectedVariantUrl ||
        x.selectedAudioUrl != y.selectedAudioUrl ||
        x.audioLabel != y.audioLabel ||
        x.qualityLabel != y.qualityLabel ||
        x.codecLabel != y.codecLabel ||
        x.targetFormat != y.targetFormat ||
        x.totalBytes != y.totalBytes ||
        x.downloadedBytes != y.downloadedBytes ||
        x.totalUnits != y.totalUnits ||
        x.completedUnits != y.completedUnits ||
        x.progress != y.progress ||
        x.speedBytesPerSec != y.speedBytesPerSec ||
        x.outputPath != y.outputPath ||
        x.errorMsg != y.errorMsg ||
        x.updatedAt != y.updatedAt) {
      return false;
    }
  }
  return true;
}
