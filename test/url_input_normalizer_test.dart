import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:litedl/features/browser/url_input_normalizer.dart';

void main() {
  group('UrlInputNormalizer 输入识别', () {
    test('空输入不导航', () {
      expect(UrlInputNormalizer.normalize('', desktopUa: false), isNull);
      expect(UrlInputNormalizer.normalize('   ', desktopUa: true), isNull);
    });

    test('默认使用 Google 搜索引擎，支持切换 DuckDuckGo/Startpage/Bing 与自定义模板', () {
      expect(
        UrlInputNormalizer.normalize('电影', desktopUa: true),
        '${SearchEngineConfig.googlePrefix}${Uri.encodeComponent('电影')}',
      );
      expect(
        UrlInputNormalizer.normalize('电影', desktopUa: false),
        '${SearchEngineConfig.googlePrefix}${Uri.encodeComponent('电影')}',
      );

      const ddg = SearchEngineConfig(mode: SearchEngineMode.duckduckgo);
      expect(
        UrlInputNormalizer.normalize('电影', desktopUa: true, searchEngine: ddg),
        '${SearchEngineConfig.duckDuckGoPrefix}${Uri.encodeComponent('电影')}',
      );

      const sp = SearchEngineConfig(mode: SearchEngineMode.startpage);
      expect(
        UrlInputNormalizer.normalize('电影', desktopUa: false, searchEngine: sp),
        '${SearchEngineConfig.startpagePrefix}${Uri.encodeComponent('电影')}',
      );

      const bing = SearchEngineConfig(mode: SearchEngineMode.bing);
      expect(
        UrlInputNormalizer.normalize('电影', desktopUa: true, searchEngine: bing),
        '${SearchEngineConfig.bingPrefix}${Uri.encodeComponent('电影')}',
      );

      const customTpl = SearchEngineConfig(
        mode: SearchEngineMode.custom,
        customTemplate: 'https://search.example.com/?q={query}&ia=web',
      );
      expect(
        UrlInputNormalizer.normalize(
          'flutter',
          desktopUa: false,
          searchEngine: customTpl,
        ),
        'https://search.example.com/?q=flutter&ia=web',
      );
    });

    test('自定义引擎默认图标兜底、非法模板回退 Google', () {
      const config = SearchEngineConfig(mode: SearchEngineMode.custom);
      expect(config.customIconPath, '');
      expect(config.customDisplayName, '自定义');
      expect(SearchEngineConfig.isValidTemplate(''), isFalse);
      expect(
        SearchEngineConfig.isValidTemplate('ftp://a.com?q={query}'),
        isFalse,
      );
      expect(
        SearchEngineConfig.isValidTemplate('https://a.com?q={query}'),
        isTrue,
      );
      expect(
        config.buildSearchUrl('电影', desktopUa: false),
        '${SearchEngineConfig.googlePrefix}${Uri.encodeComponent('电影')}',
      );
    });

    test('完整 URL 原样保留 scheme 与 query', () {
      const url = 'https://a.com/v.m3u8?token=1&x=2';
      expect(UrlInputNormalizer.normalize(url, desktopUa: true), url);
    });

    test('裸域名补全 https', () {
      expect(
        UrlInputNormalizer.normalize('example.com/a', desktopUa: true),
        'https://example.com/a',
      );
    });

    test('无法识别为主机名的输入回退搜索', () {
      // 含空格 → 搜索词（默认 Google）
      expect(
        UrlInputNormalizer.normalize('hello world', desktopUa: true),
        startsWith(SearchEngineConfig.googlePrefix),
      );
      // 非法协议 → 搜索词
      expect(
        UrlInputNormalizer.normalize('ftp://a.com', desktopUa: true),
        startsWith(SearchEngineConfig.googlePrefix),
      );
      // 缺少顶级域 → 搜索词
      expect(
        UrlInputNormalizer.normalize('localhost', desktopUa: true),
        startsWith(SearchEngineConfig.googlePrefix),
      );
    });
  });

  group('手机版自动切换移动站', () {
    test('百度首页与结果页都换成 m.baidu.com 且保留路径查询', () {
      expect(
        UrlInputNormalizer.normalize('www.baidu.com', desktopUa: false),
        'https://m.baidu.com',
      );
      expect(
        UrlInputNormalizer.normalize(
          'www.baidu.com/s?wd=abc',
          desktopUa: false,
        ),
        'https://m.baidu.com/s?wd=abc',
      );
      expect(
        UrlInputNormalizer.normalize('baidu.com', desktopUa: false),
        'https://m.baidu.com',
      );
    });

    test('桌面版不做任何域名替换', () {
      expect(
        UrlInputNormalizer.normalize('www.baidu.com', desktopUa: true),
        'https://www.baidu.com',
      );
    });

    test('子域名站点映射到对应移动域名', () {
      expect(
        UrlInputNormalizer.toMobileUrl('https://v.qq.com/x/cover.html'),
        'https://m.v.qq.com/x/cover.html',
      );
    });

    test('已是移动站或不在白名单时保持原样', () {
      expect(
        UrlInputNormalizer.toMobileUrl('https://m.baidu.com'),
        'https://m.baidu.com',
      );
      expect(
        UrlInputNormalizer.toMobileUrl('https://www.example.com/a'),
        'https://www.example.com/a',
      );
      expect(UrlInputNormalizer.toMobileUrl('about:blank'), 'about:blank');
    });

    test('mobileHost 只认「基名」表，未收录的 www 不猜测', () {
      expect(
        UrlInputNormalizer.mobileHost('www.bilibili.com'),
        'm.bilibili.com',
      );
      expect(UrlInputNormalizer.mobileHost('bilibili.com'), 'm.bilibili.com');
      expect(UrlInputNormalizer.mobileHost('m.bilibili.com'), isNull);
      expect(UrlInputNormalizer.mobileHost('www.unknown-site.com'), isNull);
    });

    test('切回桌面版时移动站还原为桌面站', () {
      expect(
        UrlInputNormalizer.toDesktopUrl('https://m.baidu.com/s?wd=a'),
        'https://www.baidu.com/s?wd=a',
      );
      // 基名自带子域的还原为键本身，不补 www。
      expect(
        UrlInputNormalizer.toDesktopUrl('https://m.v.qq.com/x'),
        'https://v.qq.com/x',
      );
      // 非移动站与非白名单移动站保持原样。
      expect(
        UrlInputNormalizer.toDesktopUrl('https://www.baidu.com'),
        'https://www.baidu.com',
      );
      expect(
        UrlInputNormalizer.toDesktopUrl('https://m.example.com'),
        'https://m.example.com',
      );
    });
  });
}
