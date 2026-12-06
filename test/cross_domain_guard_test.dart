import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/browser/cross_domain_guard.dart';

void main() {
  group('站点键解析', () {
    test('子域归并到可注册域名', () {
      expect(
        CrossDomainGuard.siteKeyOfUrl('https://m.baidu.com/s?wd=1'),
        'baidu.com',
      );
      expect(CrossDomainGuard.siteKeyOfUrl('https://v.qq.com/x'), 'qq.com');
      expect(CrossDomainGuard.siteKeyOfUrl('https://A.Example.COM/p'), 'example.com');
    });

    test('多段公共后缀取最后三段', () {
      expect(
        CrossDomainGuard.siteKeyOfUrl('https://news.sina.com.cn/'),
        'sina.com.cn',
      );
      expect(
        CrossDomainGuard.siteKeyOfUrl('https://shop.example.com.cn/'),
        'example.com.cn',
      );
      expect(CrossDomainGuard.siteKeyOfUrl('https://a.b.co.uk/'), 'b.co.uk');
    });

    test('IP 与单段主机整体比较', () {
      expect(
        CrossDomainGuard.siteKeyOfUrl('http://192.168.1.10:8080/x'),
        '192.168.1.10',
      );
      expect(
        CrossDomainGuard.siteKeyOfUrl('http://localhost:3000/'),
        'localhost',
      );
      expect(CrossDomainGuard.siteKeyOfUrl('http://[::1]:8080/'), '::1');
    });

    test('非 http(s)、空串与非法输入返回 null', () {
      expect(CrossDomainGuard.siteKeyOfUrl('about:blank'), isNull);
      expect(CrossDomainGuard.siteKeyOfUrl('intent://scan/#Intent'), isNull);
      expect(CrossDomainGuard.siteKeyOfUrl(''), isNull);
      expect(CrossDomainGuard.siteKeyOfUrl('not a url'), isNull);
    });
  });

  group('跳转决策', () {
    test('停在空文档时首个导航直接放行', () {
      final guard = CrossDomainGuard();
      expect(guard.currentSite, isNull);
      expect(guard.check('https://m.baidu.com/'), CrossSiteVerdict.allow);
    });

    test('同站子域切换不询问', () {
      final guard = CrossDomainGuard()..enter('https://www.baidu.com/');
      expect(guard.check('https://m.baidu.com/s?wd=1'), CrossSiteVerdict.allow);
      expect(guard.currentSite, 'baidu.com');
    });

    test('首次跨站要询问，落地后同站不再询问', () {
      final guard = CrossDomainGuard()..enter('https://example.com/');
      expect(
        guard.check('https://www.iana.org/domains/example'),
        CrossSiteVerdict.ask,
      );
      guard.enter('https://www.iana.org/domains/example');
      expect(guard.check('https://www.iana.org/help'), CrossSiteVerdict.allow);
    });

    test('被拒绝的目标不算已访问，下次仍询问', () {
      final guard = CrossDomainGuard()..enter('https://example.com/');
      expect(guard.check('https://evil.test/a'), CrossSiteVerdict.ask);
      expect(guard.check('https://evil.test/a'), CrossSiteVerdict.ask);
      expect(guard.hasVisited('https://evil.test/a'), isFalse);
    });

    test('开关关闭时一律放行', () {
      final guard = CrossDomainGuard(enabled: false)
        ..enter('https://example.com/');
      expect(guard.check('https://evil.test/a'), CrossSiteVerdict.allow);
    });

    test('地址栏等显式导航放行并记入已访问', () {
      final guard = CrossDomainGuard()..enter('https://example.com/');
      expect(
        guard.check('https://m.sm.cn/', userInitiated: true),
        CrossSiteVerdict.allow,
      );
      expect(guard.hasVisited('https://m.sm.cn/a'), isTrue);
      expect(guard.check('https://m.sm.cn/a'), CrossSiteVerdict.allow);
    });

    test('后退回会话内访问过的站点不询问', () {
      final guard = CrossDomainGuard()..enter('https://example.com/');
      guard.enter('https://www.iana.org/');
      expect(guard.check('https://example.com/again'), CrossSiteVerdict.allow);
    });

    test('进入空文档不会污染当前站点', () {
      final guard = CrossDomainGuard()..enter('https://example.com/');
      guard.enter('about:blank');
      expect(guard.currentSite, 'example.com');
      expect(guard.check('https://evil.test/'), CrossSiteVerdict.ask);
    });

    test('非 http(s) 目标不参与判定', () {
      final guard = CrossDomainGuard()..enter('https://example.com/');
      expect(guard.check('intent://scan/#Intent'), CrossSiteVerdict.allow);
      expect(guard.check('blob:https://example.com/x'), CrossSiteVerdict.allow);
    });
  });
}
