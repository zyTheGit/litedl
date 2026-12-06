String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const kb = 1024;
  const mb = 1024 * 1024;
  const gb = 1024 * 1024 * 1024;
  if (bytes >= gb) {
    return '${(bytes / gb).toStringAsFixed(2)} GB';
  }
  if (bytes >= mb) {
    return '${(bytes / mb).toStringAsFixed(bytes >= 100 * mb ? 0 : 1)} MB';
  }
  if (bytes >= kb) {
    return '${(bytes / kb).toStringAsFixed(0)} KB';
  }
  return '$bytes B';
}

String formatSpeed(int bytesPerSec) {
  if (bytesPerSec <= 0) return '0 KB/s';
  const kb = 1024;
  const mb = 1024 * 1024;
  if (bytesPerSec >= mb) {
    return '${(bytesPerSec / mb).toStringAsFixed(1)} MB/s';
  }
  return '${(bytesPerSec / kb).toStringAsFixed(0)} KB/s';
}

String formatDuration(double seconds) {
  if (seconds <= 0) return '00:00';
  final totalSec = seconds.round();
  final h = totalSec ~/ 3600;
  final m = (totalSec % 3600) ~/ 60;
  final s = totalSec % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  if (h > 0) {
    return '$h:${two(m)}:${two(s)}';
  }
  return '${two(m)}:${two(s)}';
}

/// 浏览记录里的相对时间：刚刚 / N 分钟前 / N 小时前 / 昨天 / M月D日 / YYYY/M/D。
///
/// [now] 仅用于测试注入固定时钟。
String formatRelativeTime(int millis, {DateTime? now}) {
  if (millis <= 0) return '';
  final at = DateTime.fromMillisecondsSinceEpoch(millis);
  final current = now ?? DateTime.now();
  final diff = current.difference(at);
  if (diff.isNegative || diff.inSeconds < 60) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (current.year == at.year &&
      current.month == at.month &&
      current.day == at.day) {
    return '${diff.inHours} 小时前';
  }
  final yesterday = current.subtract(const Duration(days: 1));
  if (at.year == yesterday.year &&
      at.month == yesterday.month &&
      at.day == yesterday.day) {
    return '昨天';
  }
  if (at.year == current.year) return '${at.month} 月 ${at.day} 日';
  return '${at.year}/${at.month}/${at.day}';
}

String formatBitrate(int bps) {  if (bps <= 0) return '';
  if (bps >= 1000000) {
    return '${(bps / 1000000).toStringAsFixed(1)} Mbps';
  }
  return '${(bps / 1000).round()} kbps';
}

String formatSpeedLimitLabel(int bytesPerSec) {
  if (bytesPerSec <= 0) return '不限速';
  const mb = 1024 * 1024;
  if (bytesPerSec >= mb && bytesPerSec % mb == 0) {
    return '${bytesPerSec ~/ mb} MB/s';
  }
  if (bytesPerSec >= mb) {
    return '${(bytesPerSec / mb).toStringAsFixed(1)} MB/s';
  }
  return '${(bytesPerSec / 1024).round()} KB/s';
}

String sanitizeFileName(String input) {
  final cleaned = input.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
  if (cleaned.isEmpty) return 'LiteDL_Video';
  return cleaned.length > 80 ? cleaned.substring(0, 80) : cleaned;
}

bool looksLikeVideoUrl(String raw) {
  final trimmed = raw.trim().toLowerCase();
  if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
    return false;
  }
  final pathOnly = trimmed.split('?').first.split('#').first;
  return pathOnly.endsWith('.m3u8') ||
      pathOnly.endsWith('.mp4') ||
      pathOnly.endsWith('.mkv') ||
      trimmed.contains('.m3u8');
}
