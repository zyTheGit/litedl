import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/browser/sniff_filter_pipeline.dart';

SniffSummary _summary({bool drm = false, bool encrypted = false}) => SniffSummary(
      sourceUrl: 'https://cdn.com/a.m3u8',
      sourceType: SourceType.m3u8,
      isLive: false,
      isDrm: drm,
      durationSec: 60,
      totalBytes: 1024,
      supportsRange: true,
      qualityLabel: '1080p',
      codecLabel: 'H.264',
      multiVariant: false,
      isEncrypted: encrypted,
    );

SniffItem _item({
  required String url,
  String pageTitle = '',
  String pageName = '',
  SniffSummary? summary,
  bool probing = false,
  String? probeError,
}) =>
    SniffItem(
      id: 'id_$url',
      url: url,
      pageTitle: pageTitle,
      pageName: pageName,
      headers: const {},
      probing: probing,
      probeError: probeError,
      summary: summary,
      capturedAt: 0,
    );

SniffFilterResult _filter(List<SniffItem> items, {String search = ''}) =>
    SniffFilterPipeline.filter(
      items: items,
      blacklist: const [],
      whitelist: const [],
      search: search,
    );

void main() {
  group('SniffFilterPipeline 无效流', () {
    test('探测失败、DRM、加密条目被隐藏并计数，探测中保留', () {
      final items = [
        _item(url: 'https://cdn.com/ok.m3u8', summary: _summary()),
        _item(url: 'https://cdn.com/fail.mp4', probeError: 'HTTP 404'),
        _item(url: 'https://cdn.com/drm.m3u8', summary: _summary(drm: true)),
        _item(url: 'https://cdn.com/enc.m3u8', summary: _summary(encrypted: true)),
        _item(url: 'https://cdn.com/pending.m3u8', probing: true),
      ];

      final result = _filter(items);

      expect(result.visible.map((e) => e.url), [
        'https://cdn.com/ok.m3u8',
        'https://cdn.com/pending.m3u8',
      ]);
      expect(result.invalidCount, 3);
      expect(result.filteredCount, 0);
    });

    test('无效条目不受搜索影响，始终隐藏', () {
      final items = [
        _item(url: 'https://cdn.com/drm.m3u8', summary: _summary(drm: true)),
      ];
      final result = _filter(items, search: 'drm');
      expect(result.visible, isEmpty);
      expect(result.invalidCount, 1);
    });
  });

  group('SniffFilterPipeline 搜索', () {
    test('百分号编码的中文文件名解码后可命中', () {
      final items = [
        _item(
          url: 'https://cdn.com/video/%E6%B5%8B%E8%AF%95%E8%A7%86%E9%A2%91.mp4',
        ),
      ];
      expect(_filter(items, search: '测试视频').visible, hasLength(1));
      expect(_filter(items, search: '不存在的名字').visible, isEmpty);
    });

    test('可按来源页真实标题搜索', () {
      final items = [
        _item(
          url: 'https://cdn.com/a.m3u8',
          pageTitle: 'https://site.com/watch/1',
          pageName: '热门电影 1080P',
        ),
      ];
      expect(_filter(items, search: '热门电影').visible, hasLength(1));
    });

    test('非法百分号编码不抛异常', () {
      final items = [_item(url: 'https://cdn.com/100%.mp4')];
      expect(_filter(items, search: '100%').visible, hasLength(1));
    });
  });
}
