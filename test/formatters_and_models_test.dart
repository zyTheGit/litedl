import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/shared/utils/formatters.dart';

void main() {
  group('formatters', () {
    test('formatBytes handles B, KB, MB, GB cleanly', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(2048), '2 KB');
      expect(formatBytes(5 * 1024 * 1024 + 512 * 1024), '5.5 MB');
      expect(formatBytes(120 * 1024 * 1024), '120 MB');
      expect(formatBytes((1.24 * 1024 * 1024 * 1024).round()), '1.24 GB');
    });

    test('formatSpeed formats KB/s and MB/s', () {
      expect(formatSpeed(0), '0 KB/s');
      expect(formatSpeed(500 * 1024), '500 KB/s');
      expect(formatSpeed((4.2 * 1024 * 1024).round()), '4.2 MB/s');
    });

    test('formatDuration handles mm:ss and h:mm:ss', () {
      expect(formatDuration(0), '00:00');
      expect(formatDuration(125), '02:05');
      expect(formatDuration(3665), '1:01:05');
    });

    test('sanitizeFileName strips illegal chars and truncates', () {
      expect(sanitizeFileName('a/b:c*d?e"f<g>h|i'), 'a_b_c_d_e_f_g_h_i');
      expect(sanitizeFileName('   '), 'LiteDL_Video');
    });

    test('looksLikeVideoUrl detects m3u8, mp4, mkv URLs', () {
      expect(looksLikeVideoUrl('https://cdn.example.org/ep01/master.m3u8?token=1'), isTrue);
      expect(looksLikeVideoUrl('http://cdn.example.org/video.mp4'), isTrue);
      expect(looksLikeVideoUrl('https://cdn.example.org/movie.MKV'), isTrue);
      expect(looksLikeVideoUrl('https://example.org/index.html'), isFalse);
      expect(looksLikeVideoUrl('not a url'), isFalse);
    });

    test('formatRelativeTime 覆盖刚刚到跨年的分档', () {
      final now = DateTime(2026, 12, 6, 12, 0);
      int at(DateTime t) => t.millisecondsSinceEpoch;

      expect(formatRelativeTime(0, now: now), '');
      expect(formatRelativeTime(at(now.subtract(const Duration(seconds: 20))), now: now), '刚刚');
      expect(formatRelativeTime(at(now.subtract(const Duration(minutes: 5))), now: now), '5 分钟前');
      // 同日 3 小时前 → 小时档
      expect(formatRelativeTime(at(DateTime(2026, 12, 6, 9, 0)), now: now), '3 小时前');
      // 跨日但不足 48h → 昨天
      expect(formatRelativeTime(at(DateTime(2026, 12, 5, 22, 0)), now: now), '昨天');
      // 同年更早 → M 月 D 日
      expect(formatRelativeTime(at(DateTime(2026, 3, 1, 8, 0)), now: now), '3 月 1 日');
      // 跨年 → 全日期
      expect(formatRelativeTime(at(DateTime(2025, 3, 1, 8, 0)), now: now), '2025/3/1');
    });
  });

  group('models', () {
    test('ProbeResult & DownloadTask parse maps cleanly', () {
      final probe = ProbeResult.fromMap({
        'sourceUrl': 'https://cdn.example.org/master.m3u8',
        'sourceType': 'M3U8',
        'isLive': false,
        'isDrm': false,
        'durationSec': 600.0,
        'totalBytes': 120000000,
        'supportsRange': true,
        'suggestedName': 'ep01',
        'isFmp4': false,
        'variants': [
          {
            'url': 'https://cdn.example.org/1080_hevc.m3u8',
            'qualityLabel': '1080p',
            'codecLabel': 'H.265',
            'bandwidth': 3800000,
            'width': 1920,
            'height': 1080,
            'estimatedBytes': 120000000,
          },
          {
            'url': 'https://cdn.example.org/1080_avc.m3u8',
            'qualityLabel': '1080p',
            'codecLabel': 'H.264',
            'bandwidth': 5200000,
            'width': 1920,
            'height': 1080,
            'estimatedBytes': 160000000,
          },
        ],
      });

      expect(probe.sourceType, SourceType.m3u8);
      expect(probe.variants.length, 2);
      expect(probe.variants.first.codecLabel, 'H.265');

      final task = DownloadTask.fromMap({
        'id': 't1',
        'name': 'ep01',
        'sourceUrl': probe.sourceUrl,
        'sourceType': 'M3U8',
        'selectedVariantUrl': probe.variants.first.url,
        'qualityLabel': '1080p',
        'codecLabel': 'H.265',
        'variants': probe.variants.map((v) => v.toMap()).toList(),
        'targetFormat': 'MP4',
        'headers': {'Referer': 'https://example.org/'},
        'status': 'DOWNLOADING',
        'queueOrder': 0,
        'totalBytes': 120000000,
        'downloadedBytes': 60000000,
        'totalUnits': 100,
        'completedUnits': 50,
        'progress': 0.5,
        'speedBytesPerSec': 2097152,
      });

      expect(task.status, TaskStatus.downloading);
      expect(task.canSwitchQuality, isTrue);
      expect(task.headers['Referer'], 'https://example.org/');
    });
  });
}
