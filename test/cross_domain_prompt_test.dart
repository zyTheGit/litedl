import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/browser/browser_navigation_gate.dart';
import 'package:litedl/features/browser/cross_domain_dialog.dart';
import 'package:litedl/features/browser/cross_domain_guard.dart';
import 'package:litedl/shared/theme/app_theme.dart';

NavigationAction _action(String url) {
  return NavigationAction(
    request: URLRequest(url: WebUri(url)),
    isForMainFrame: true,
    hasGesture: true,
    isRedirect: false,
  );
}

void main() {
  group('确认弹框', () {
    testWidgets('展示两端站点与完整地址，取消返回 cancel', (tester) async {
      CrossDomainPromptResult? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    result = await showCrossDomainPrompt(
                      context,
                      fromHost: 'example.com',
                      targetHost: 'www.iana.org',
                      targetUrl: 'https://www.iana.org/domains/example',
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('确认跳转'), findsOneWidget);
      expect(find.text('当前站点'), findsOneWidget);
      expect(find.text('example.com'), findsOneWidget);
      expect(find.text('目标站点'), findsOneWidget);
      expect(find.text('www.iana.org'), findsOneWidget);
      expect(find.text('https://www.iana.org/domains/example'), findsOneWidget);
      expect(find.text('可在「设置 · 嗅探」中关闭该提醒'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(result, CrossDomainPromptResult.cancel);
    });

    testWidgets('没有来源站点时回落为占位符，继续返回 proceed', (tester) async {
      CrossDomainPromptResult? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.dark),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    result = await showCrossDomainPrompt(
                      context,
                      fromHost: null,
                      targetHost: 'evil.test',
                      targetUrl: 'https://evil.test/landing',
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('—'), findsOneWidget);

      await tester.tap(find.text('继续访问'));
      await tester.pumpAndSettle();
      expect(result, CrossDomainPromptResult.proceed);
    });
  });

  group('导航闸门', () {
    late BrowserNavigationGate gate;
    late List<String> logs;

    Future<void> pumpGate(WidgetTester tester, {bool enabled = true}) async {
      logs = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Builder(
            builder: (context) {
              gate = BrowserNavigationGate(
                guard: CrossDomainGuard(enabled: enabled)
                  ..enter('https://example.com/'),
                confirmEnabled: () => enabled,
                context: () => context,
                onLog: logs.add,
              );
              return const Scaffold(body: SizedBox.expand());
            },
          ),
        ),
      );
    }

    testWidgets('外部协议直接拦截且不弹框', (tester) async {
      await pumpGate(tester);
      final policy = await gate.onNavigation(_action('intent://scan/#Intent'));
      expect(policy, NavigationActionPolicy.CANCEL);
      expect(find.text('确认跳转'), findsNothing);
      expect(logs.single, contains('拦截外部协议'));
    });

    testWidgets('同站子域直接放行', (tester) async {
      await pumpGate(tester);
      final policy = await gate.onNavigation(
        _action('https://m.example.com/page'),
      );
      expect(policy, NavigationActionPolicy.ALLOW);
      expect(find.text('确认跳转'), findsNothing);
    });

    testWidgets('跨站弹框，取消则阻止导航', (tester) async {
      await pumpGate(tester);
      final future = gate.onNavigation(
        _action('https://www.iana.org/domains/example'),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('确认跳转'), findsOneWidget);
      expect(find.text('www.iana.org'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      expect(await future, NavigationActionPolicy.CANCEL);
      expect(logs.join('\n'), contains('已取消跨站跳转'));
    });

    testWidgets('跨站弹框，继续则放行并记住该站点', (tester) async {
      await pumpGate(tester);
      final future = gate.onNavigation(
        _action('https://www.iana.org/domains/example'),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.tap(find.text('继续访问'));
      await tester.pumpAndSettle();

      expect(await future, NavigationActionPolicy.ALLOW);
      expect(logs.join('\n'), contains('确认跨站跳转'));

      // 已同意过的站点再次导航不再询问。
      final again = await gate.onNavigation(
        _action('https://www.iana.org/help'),
      );
      expect(again, NavigationActionPolicy.ALLOW);
      expect(find.text('确认跳转'), findsNothing);
    });

    testWidgets('开关关闭后跨站也直接放行', (tester) async {
      await pumpGate(tester, enabled: false);
      final policy = await gate.onNavigation(_action('https://evil.test/a'));
      expect(policy, NavigationActionPolicy.ALLOW);
      expect(find.text('确认跳转'), findsNothing);
    });

    testWidgets('显式导航绕过确认', (tester) async {
      await pumpGate(tester);
      gate.allowExplicit('https://evil.test/a');
      final policy = await gate.onNavigation(_action('https://evil.test/a'));
      expect(policy, NavigationActionPolicy.ALLOW);
      expect(find.text('确认跳转'), findsNothing);
    });
  });
}
