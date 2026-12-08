import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/browser_navigation_gate.dart';
import 'package:litedl/features/browser/cross_domain_block_sheet.dart';
import 'package:litedl/features/browser/cross_domain_dialog.dart';
import 'package:litedl/features/browser/cross_domain_guard.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

NavigationAction _action(String url) => NavigationAction(
      request: URLRequest(url: WebUri(url)),
      isForMainFrame: true,
      hasGesture: true,
      isRedirect: false,
    );

Future<DownloadsController> _makeController() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppSettingsStore.create();
  final controller = DownloadsController(
    gateway: FakeDownloadEngineGateway(),
    settingsStore: store,
  );
  await controller.init();
  return controller;
}

void main() {
  group('加黑弹层', () {
    testWidgets('预填目标域名，编辑后返回修改后的关键字', (tester) async {
      String? keyword;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    keyword = await showBlockDomainSheet(context, defaultKeyword: 'evil.test');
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

      expect(find.text('加入嗅探黑名单'), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'evil.test');

      await tester.enterText(find.byType(TextField), '  cdn.evil.test  ');
      await tester.tap(find.text('加入黑名单'));
      await tester.pumpAndSettle();
      expect(keyword, 'cdn.evil.test');
    });

    testWidgets('取消返回 null，空关键字不关闭弹层', (tester) async {
      String? keyword;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.dark),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    keyword = await showBlockDomainSheet(context, defaultKeyword: 'evil.test');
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

      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.text('加入黑名单'));
      await tester.pumpAndSettle();
      expect(find.text('加入嗅探黑名单'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(keyword, isNull);
    });
  });

  group('一键加黑', () {
    testWidgets('弹窗加黑按钮返回 blockDomain', (tester) async {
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
                      targetHost: 'evil.test',
                      targetUrl: 'https://evil.test/a',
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
      await tester.tap(find.text('加黑此域名'));
      await tester.pumpAndSettle();
      expect(result, CrossDomainPromptResult.blockDomain);
    });

    testWidgets('闸门加黑后阻止导航并写入关键字', (tester) async {
      final blocked = <String>[];
      final logs = <String>[];
      late BrowserNavigationGate gate;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Builder(
            builder: (context) {
              gate = BrowserNavigationGate(
                guard: CrossDomainGuard(enabled: true)..enter('https://example.com/'),
                confirmEnabled: () => true,
                context: () => context,
                onLog: logs.add,
                onBlockDomain: (keyword) async => blocked.add(keyword),
              );
              return const Scaffold(body: SizedBox.expand());
            },
          ),
        ),
      );

      final future = gate.onNavigation(_action('https://evil.test/a'));
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.tap(find.text('加黑此域名'));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'evil.test');

      await tester.tap(find.text('加入黑名单'));
      await tester.pumpAndSettle();

      expect(blocked, ['evil.test']);
      expect(await future, NavigationActionPolicy.CANCEL);
      expect(logs.join('\n'), contains('已加入黑名单 evil.test'));
      expect(logs.join('\n'), contains('已取消跨站跳转'));
    });

    testWidgets('blockDomainKeyword 写入黑名单并提示', (tester) async {
      final controller = await _makeController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => blockDomainKeyword(context, controller, 'evil.test'),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();

      expect(controller.blacklist.map((r) => r.keyword), contains('evil.test'));
      expect(find.text('已加入嗅探黑名单：evil.test'), findsOneWidget);
    });
  });
}
