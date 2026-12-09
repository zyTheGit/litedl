import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/player/quality_selector.dart';

VideoVariant variant(
  String label, {
  int height = 0,
  int bandwidth = 0,
  String codec = 'H.264',
  String? url,
  bool separateAudio = false,
}) {
  return VideoVariant(
    url: url ?? 'https://cdn.example.org/$label.m3u8',
    qualityLabel: label,
    codecLabel: codec,
    height: height,
    bandwidth: bandwidth,
    audioTracks: separateAudio
        ? const [
            AudioTrackOption(groupId: 'a', url: 'https://cdn.example.org/a.m3u8', name: 'en'),
          ]
        : const [],
    hasSeparateAudio: separateAudio,
  );
}

void main() {
  group('PlayerQuality.fromVariants', () {
    test('按高度降序排列，同高度 H.265 优先，再按带宽', () {
      final options = PlayerQuality.fromVariants([
        variant('360P', height: 360, bandwidth: 800),
        variant('720P', height: 720, bandwidth: 2500),
        variant('720P-H264', height: 720, bandwidth: 3000),
        variant('720P-H265', height: 720, bandwidth: 2000, codec: 'H.265'),
        variant('1080P', height: 1080, bandwidth: 5000),
      ]);

      expect(options.map((e) => e.label), [
        '1080P',
        '720P-H265',
        '720P-H264',
        '720P',
        '360P',
      ]);
    });

    test('剔除空地址、重复地址与独立音轨变体', () {
      final options = PlayerQuality.fromVariants([
        variant('1080P', height: 1080, url: ''),
        variant('720P', height: 720, url: 'https://cdn/x.m3u8'),
        variant('720P-dup', height: 720, url: 'https://cdn/x.m3u8'),
        variant('480P', height: 480, separateAudio: true),
      ]);

      expect(options.map((e) => e.label), ['720P']);
    });

    test('缺失画质名时回退分辨率为标签', () {
      final options = PlayerQuality.fromVariants([
        variant('', height: 540),
        variant('默认画质', height: 0, url: 'https://cdn/master.m3u8'),
      ]);

      expect(options.map((e) => e.label), ['540P', '原画']);
    });

    test('detail 优先展示规范化编码名', () {
      final options = PlayerQuality.fromVariants([
        variant('1080P', height: 1080, codec: 'H.265/HEVC'),
      ]);

      expect(options.single.detail, '1080P · H.265');
    });
  });

  group('QualitySelector', () {
    final options = PlayerQuality.fromVariants([
      variant('1080P', height: 1080),
      variant('720P', height: 720),
      variant('480P', height: 480),
    ]);

    QualitySelector fresh() => QualitySelector(options: options);

    test('默认最高档且未钉住', () {
      final selector = fresh();
      expect(selector.index, 0);
      expect(selector.current.label, '1080P');
      expect(selector.pinned, isFalse);
      expect(selector.canDowngrade, isTrue);
    });

    test('短于阈值的瞬时缓冲抖动不触发降级，3 次真实缓冲触发降一档', () {
      final selector = fresh();
      const now = Duration(seconds: 100);

      // 3 次 < 1.5s 的瞬时抖动：不触发降级。
      for (var i = 0; i < 3; i++) {
        final t = now + Duration(seconds: i * 3);
        expect(selector.onBufferingChanged(true, t), isFalse);
        expect(selector.onBufferingChanged(false, t + const Duration(milliseconds: 500)), isFalse);
      }
      expect(selector.index, 0);

      // 3 次 >= 1.5s 的真实缓冲：第 3 次结束时自动降一档。
      for (var i = 0; i < 3; i++) {
        final t = now + Duration(seconds: 10 + i * 3);
        expect(selector.onBufferingChanged(true, t), isFalse);
        final downgraded = selector.onBufferingChanged(false, t + const Duration(seconds: 2));
        expect(downgraded, i == 2);
      }
      expect(selector.index, 1);
      expect(selector.current.label, '720P');
    });

    test('持续卡顿超过阈值触发一次降级，并在冷却期内不再连续降级', () {
      final selector = fresh();
      const now = Duration(seconds: 100);

      selector.onBufferingChanged(true, now);
      expect(selector.checkSustainedBuffering(now + const Duration(seconds: 5)), isFalse);
      expect(selector.checkSustainedBuffering(now + const Duration(seconds: 6)), isTrue);
      expect(selector.index, 1);

      // 冷却期 30s 内不再连续降级。
      expect(selector.checkSustainedBuffering(now + const Duration(seconds: 20)), isFalse);
      expect(selector.index, 1);

      // 冷却期过后再次持续卡死才会降到下一档。
      expect(selector.checkSustainedBuffering(now + const Duration(seconds: 37)), isTrue);
      expect(selector.index, 2);
    });

    test('重复的缓冲 true 事件只计一次', () {
      final selector = fresh();
      const now = Duration(seconds: 100);

      selector.onBufferingChanged(true, now);
      selector.onBufferingChanged(true, now + const Duration(seconds: 1));
      selector.onBufferingChanged(true, now + const Duration(seconds: 2));

      expect(selector.index, 0);
    });

    test('超出时间窗口的旧缓冲不计入', () {
      final selector = fresh();
      const now = Duration(seconds: 100);

      selector.onBufferingChanged(true, now);
      selector.onBufferingChanged(false, now + const Duration(seconds: 2));
      selector.onBufferingChanged(true, now + const Duration(seconds: 31));
      selector.onBufferingChanged(false, now + const Duration(seconds: 33));
      selector.onBufferingChanged(true, now + const Duration(seconds: 35));

      expect(selector.onBufferingChanged(false, now + const Duration(seconds: 37)), isFalse);
      expect(selector.index, 0);
    });

    test('已是最低档时不再降级', () {
      final selector = fresh();
      const now = Duration(seconds: 100);
      var sec = 0;
      bool stall() {
        final start = now + Duration(seconds: sec);
        sec += 3;
        selector.onBufferingChanged(true, start);
        return selector.onBufferingChanged(false, start + const Duration(seconds: 2));
      }

      // 第一轮降级到 720P
      for (var i = 0; i < 3; i++) {
        stall();
      }
      expect(selector.index, 1);

      // 跳过 30s 冷却期后第二轮降级到 480P（最低档）
      sec += 35;
      for (var i = 0; i < 3; i++) {
        stall();
      }
      expect(selector.index, 2);

      // 冷却期后再卡顿也不会再降级
      sec += 35;
      var downgraded = false;
      for (var i = 0; i < 3; i++) {
        downgraded = stall() || downgraded;
      }
      expect(downgraded, isFalse);
      expect(selector.index, 2);
    });

    test('手动钉档后不再自动降级，恢复自动后继续生效', () {
      final selector = fresh()..pin(0);
      const now = Duration(seconds: 100);

      for (var i = 0; i < 3; i++) {
        final t = now + Duration(seconds: i * 3);
        selector.onBufferingChanged(true, t);
        selector.onBufferingChanged(false, t + const Duration(seconds: 2));
      }
      expect(selector.index, 0);

      selector.resumeAuto();
      for (var i = 0; i < 3; i++) {
        final t = now + Duration(seconds: 20 + i * 3);
        selector.onBufferingChanged(true, t);
        selector.onBufferingChanged(false, t + const Duration(seconds: 2));
      }
      expect(selector.index, 1);
    });

    test('pin 越界会被收敛到合法范围', () {
      final selector = fresh()..pin(99);
      expect(selector.index, options.length - 1);
      expect(selector.canDowngrade, isFalse);
    });
  });
}
