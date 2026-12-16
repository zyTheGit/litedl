import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/browser_more_sheet.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/features/browser/sniff_floating_pill.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('SniffFloatingPill 0 结果隐藏，捕获后探头展示并在超时后缩成贴边小耳朵，支持轻点直达与2D拖拽吸边', (
    tester,
  ) async {
    final store = await AppSettingsStore.create();
    final gateway = FakeDownloadEngineGateway();
    final downloads = DownloadsController(
      gateway: gateway,
      settingsStore: store,
    );
    await downloads.init();
    final sniff = SniffController(gateway: gateway, downloads: downloads);
    addTearDown(sniff.dispose);

    var pillTapped = 0;
    var pageTapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 600,
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => pageTapped++,
                    child: const SizedBox.expand(),
                  ),
                ),
                Positioned.fill(
                  child: SniffFloatingPill(
                    sniff: sniff,
                    dockDelay: const Duration(milliseconds: 2000),
                    onTap: () => pillTapped++,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('sniffFloatingPill')), findsNothing);

    // 1. 捕获 1 条：立即处于右贴边探头态（显示「嗅探」与数字 1）
    sniff.capture(url: 'https://cdn.example.com/movie.m3u8', pageTitle: '正片');
    await tester.pumpAndSettle();

    final pillFinder = find.byKey(const Key('sniffFloatingPill'));
    expect(pillFinder, findsOneWidget);
    expect(find.text('嗅探'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    final peekWidth = tester.getSize(pillFinder).width;
    expect(tester.getTopRight(pillFinder).dx, closeTo(360.0, 1.0));

    // 2. 超时后自动缩成右边缘半隐小耳朵（「嗅探」文字收起、宽度明显缩小、仍紧贴右边缘）
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('嗅探'), findsNothing);
    expect(find.text('1'), findsOneWidget);
    final dockedRect = tester.getRect(pillFinder);
    expect(dockedRect.width, lessThan(peekWidth));
    expect(dockedRect.right, closeTo(360.0, 1.0));

    // 3. 空白区域（含与小耳朵同水平行左侧区域）点击必须透传到底层页面
    await tester.tapAt(Offset(40, dockedRect.center.dy));
    expect(pageTapped, 1);

    // 4. 轻点贴边小耳朵直接触发打开嗅探抽屉
    await tester.tap(pillFinder);
    expect(pillTapped, 1);

    // 5. 向左上方拖拽并松手：自动吸附到左侧边缘、纵坐标上移并重新探头
    final before = tester.getTopLeft(pillFinder);
    await tester.drag(pillFinder, const Offset(-260, -180));
    await tester.pumpAndSettle();
    final after = tester.getTopLeft(pillFinder);
    expect(after.dx, closeTo(0.0, 1.0));
    expect(after.dy, lessThan(before.dy));
    expect(find.text('嗅探'), findsOneWidget);

    // 等其再次缩回贴边
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('嗅探'), findsNothing);

    // 6. 捕获第 2 条资源时重新探头展示「嗅探」与数字 2
    sniff.capture(url: 'https://cdn.example.com/movie2.mp4', pageTitle: '花絮');
    await tester.pumpAndSettle();
    expect(find.text('嗅探'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    // 清空假时钟里剩余的 dock 定时器
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('showBrowserMoreSheet 不再包含后退/前进/刷新/关闭页面，仅保留菜单项', (
    tester,
  ) async {
    var uaToggled = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showBrowserMoreSheet(
                  ctx,
                  desktopUaEnabled: false,
                  sniffCount: 3,
                  searchEngineLabel: 'Google',
                  bookmarkCount: 2,
                  historyCount: 5,
                  onOpenDrawer: () {},
                  onToggleUa: () => uaToggled++,
                  onOpenSearchEngine: () {},
                  onOpenBookmarks: () {},
                  onOpenHistory: () {},
                  onOpenDebug: () {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('appBottomSheetHandle')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('appBottomSheetShell'))).height,
      closeTo(600 * 0.86, 1),
    );
    expect(find.text('后退'), findsNothing);
    expect(find.text('前进'), findsNothing);
    expect(find.text('刷新'), findsNothing);
    expect(find.text('关闭页面'), findsNothing);
    expect(find.byKey(const Key('browserSheetClosePageBtn')), findsNothing);
    expect(find.text('嗅探结果'), findsOneWidget);
    expect(find.text('3 条'), findsOneWidget);
    expect(find.text('网页模式'), findsOneWidget);
    expect(find.text('手机版'), findsOneWidget);
    expect(find.text('默认搜索引擎'), findsOneWidget);
    expect(find.text('Google'), findsOneWidget);
    expect(find.text('书签收藏'), findsOneWidget);
    expect(find.text('浏览记录'), findsOneWidget);
    expect(find.text('调试诊断'), findsOneWidget);

    await tester.tap(find.text('网页模式'));
    await tester.pumpAndSettle();
    expect(uaToggled, 1);
  });

  testWidgets('showSearchEngineSheet 使用统一 86% 高度与顶部下滑方块，选内置引擎或保存自定义后自动关闭弹框', (
    tester,
  ) async {
    final store = await AppSettingsStore.create();
    final controller = DownloadsController(
      gateway: FakeDownloadEngineGateway(),
      settingsStore: store,
    );
    await controller.init();

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showSearchEngineSheet(ctx, controller),
                child: const Text('engine'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('engine'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('appBottomSheetHandle')), findsOneWidget);
    final shellSize = tester.getSize(
      find.byKey(const Key('appBottomSheetShell')),
    );
    expect(shellSize.height, closeTo(600 * 0.86, 1));
    final titleRect = tester.getRect(find.text('默认搜索引擎'));
    expect(titleRect.top, lessThan(200));

    // 选择内置搜索引擎后更新配置并自动关闭底部弹框。
    await tester.tap(find.text('DuckDuckGo'));
    await tester.pumpAndSettle();
    expect(controller.searchEngine.mode, SearchEngineMode.duckduckgo);
    expect(find.text('默认搜索引擎'), findsNothing);

    // 点击保留的「自定义」入口打开新增弹框，填写模板并保存后自动关闭底部弹框。
    await tester.tap(find.text('engine'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customSearchEngineDialog')), findsOneWidget);
    expect(find.text('新增搜索引擎'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('customEngineUrlInput')),
      'https://search.example.org/?q={query}',
    );
    await tester.tap(find.byKey(const Key('saveCustomEngineBtn')));
    await tester.pumpAndSettle();
    expect(controller.searchEngine.mode, SearchEngineMode.custom);
    expect(
      controller.searchEngine.customTemplate,
      'https://search.example.org/?q={query}',
    );
    expect(find.text('默认搜索引擎'), findsNothing);
  });
}
