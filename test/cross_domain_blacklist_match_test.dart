import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/browser/browser_navigation_gate.dart';
import 'package:litedl/features/browser/cross_domain_guard.dart';
import 'package:litedl/shared/theme/app_theme.dart';

NavigationAction _nav(String url) => NavigationAction(
      request: URLRequest(url: WebUri(url)),
      isForMainFrame: true,
      hasGesture: true,
      isRedirect: false,
    );

void main() {
  group('CrossDomainGuard 黑名单同类域名静默拦截', () {
    test('加黑子域或主域后，同类兄弟子域与主域直接静默拦截，不误伤默认词', () {
      final guard = CrossDomainGuard(enabled: true)
        ..enter('https://video.example.com/watch/1');

      const rules = [
        FilterRule(id: 'b1', keyword: 'ad', enabled: true),
        FilterRule(id: 'b2', keyword: 'preview', enabled: true),
        FilterRule(id: 'b_custom', keyword: 'a1.evil.test', enabled: true),
        FilterRule(id: 'b_kw', keyword: 'popads', enabled: true),
        FilterRule(id: 'b_off', keyword: 'disabled.test', enabled: false),
      ];

      expect(
        guard.check('https://a2.evil.test/landing', blacklist: rules),
        CrossSiteVerdict.block,
      );
      expect(
        guard.check('https://evil.test/', blacklist: rules),
        CrossSiteVerdict.block,
      );
      expect(
        guard.check('https://cdn.popads.net/jump', blacklist: rules),
        CrossSiteVerdict.block,
      );
      expect(
        guard.check('https://download.other.com/file', blacklist: rules),
        CrossSiteVerdict.ask,
      );
      expect(
        guard.check('https://preview.github.io/demo', blacklist: rules),
        CrossSiteVerdict.ask,
      );
      expect(
        guard.check('https://disabled.test/a', blacklist: rules),
        CrossSiteVerdict.ask,
      );
      expect(
        guard.check(
          'https://a2.evil.test/manual',
          userInitiated: true,
          blacklist: rules,
        ),
        CrossSiteVerdict.allow,
      );
    });

    testWidgets('加黑 a1.evil.test 时预填主域 evil.test 且后续跳 a2.evil.test 不再弹窗',
        (tester) async {
      final rules = <FilterRule>[];
      final logs = <String>[];
      late BrowserNavigationGate gate;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Builder(
            builder: (context) {
              gate = BrowserNavigationGate(
                guard: CrossDomainGuard(enabled: true)
                  ..enter('https://example.com/'),
                confirmEnabled: () => true,
                context: () => context,
                onLog: logs.add,
                blacklistProvider: () => rules,
                onBlockDomain: (kw) async {
                  rules.add(
                    FilterRule(id: 'u1', keyword: kw, enabled: true),
                  );
                },
              );
              return const Scaffold(body: SizedBox.expand());
            },
          ),
        ),
      );

      final firstFuture = gate.onNavigation(_nav('https://a1.evil.test/1'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('加黑此域名'));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'evil.test');

      await tester.tap(find.text('加入黑名单'));
      await tester.pumpAndSettle();
      expect(await firstFuture, NavigationActionPolicy.CANCEL);

      // 同一主域下的其他子域跳转：直接返回 CANCEL，不弹窗。
      final secondPolicy = await gate.onNavigation(_nav('https://a2.evil.test/2'));
      await tester.pump();
      expect(secondPolicy, NavigationActionPolicy.CANCEL);
      expect(find.text('确认跳转'), findsNothing);
      expect(logs.join('\n'), contains('黑名单自动拦截'));
    });
  });
}
