/// 应用内更新流程阶段。
enum UpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  readyToInstall,
  failed,
}

/// 最近一次失败发生在哪个环节，用于决定重试动作。
enum UpdateFailedOp { check, download, install }

/// 设置页「版本与更新」板块标题栏摘要（纯函数，便于单测）。
String updatePanelSummary({
  required UpdatePhase phase,
  required UpdateFailedOp failedOp,
  required String currentVersionName,
  required String? manifestVersionName,
  required bool isSkipped,
  required double? progress,
}) {
  switch (phase) {
    case UpdatePhase.checking:
      return '检查中…';
    case UpdatePhase.available:
      final version = manifestVersionName ?? '';
      return isSkipped ? '已忽略 v$version' : '发现 v$version';
    case UpdatePhase.downloading:
      return progress == null
          ? '下载中'
          : '下载中 ${(progress * 100).round()}%';
    case UpdatePhase.readyToInstall:
      return '待安装';
    case UpdatePhase.failed:
      return failedOp == UpdateFailedOp.download ? '下载失败' : '检查失败';
    case UpdatePhase.upToDate:
      return '已是最新';
    case UpdatePhase.idle:
      return currentVersionName.isEmpty ? '未检查' : 'v$currentVersionName';
  }
}
