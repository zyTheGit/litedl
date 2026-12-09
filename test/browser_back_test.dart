import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/app.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/browser_back_policy.dart';
import 'package:litedl/features/browser/browser_constants.dart';
import 'package:litedl/features/browser/browser_top_bar.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

void main() {
  group('browserUrlBarText', () {
    test('空文档显示为空串（交给 hint 提示），真实地址原样展示', () {
      expect(browserUrlBarText(kBrowserBlankUrl), '');
      expect(browserUrlBarText(''), '');
      expect(
        browserUrlBarText('https://a.com/video/master.m3u8?t=1'),
        'https://a.com/video/master.m3u8?t=1',
      );
    });
  });

  group('resolveBrowserBackIntent', () {
    test('嗅探 Tab 在前台且有历史 → 网页回退', () {
      expect(
        resolveBrowserBackIntent(tabActive: true, canGoBack: true),
        BrowserBackIntent.webViewBack,
      );
    });

    test('嗅探 Tab 在前台但无历史 → 退出应用', () {
      expect(
        resolveBrowserBackIntent(tabActive: true, canGoBack: false),
        BrowserBackIntent.exitApp,
      );
    });

    test('嗅探 Tab 不在前台 → 不拦截，交还系统默认退出', () {
      expect(
        resolveBrowserBackIntent(tabActive: false, canGoBack: true),
        BrowserBackIntent.exitApp,
      );
    });
  });

  Future<DownloadsController> bootController() async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppSettingsStore.create();
    final controller = DownloadsController(
      gateway: FakeDownloadEngineGateway(),
      settingsStore: store,
    );
    await controller.init();
    return controller;
  }

  testWidgets('嗅探 Tab 无历史时 PopScope 不拦截退出，后退和前进按钮均置灰', (tester) async {
    final controller = await bootController();
    await tester.pumpWidget(LiteDlApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('嗅探'));
    await tester.pumpAndSettle();

    final popScope = tester.widget<PopScope<dynamic>>(
      find.byWidgetPredicate((w) => w is PopScope, skipOffstage: false),
    );
    expect(popScope.canPop, isTrue);

    final backButton = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == '后退',
        skipOffstage: false,
      ),
    );
    final forwardButton = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == '前进',
        skipOffstage: false,
      ),
    );
    expect(backButton.onPressed, isNull);
    expect(forwardButton.onPressed, isNull);
  });

  testWidgets('BrowserTopBar 前进与后退按 canGoBack/canGoForward 切换可用态',
      (tester) async {
    final controller = await bootController();
    final sniff = SniffController(
      gateway: controller.gateway,
      downloads: controller,
    );
    final url = TextEditingController();
    final focus = FocusNode();
    addTearDown(() {
      sniff.dispose();
      url.dispose();
      focus.dispose();
    });

    Widget bar({required bool canBack, required bool canForward}) => MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(
            body: BrowserTopBar(
              urlController: url,
              urlFocusNode: focus,
              desktopUaEnabled: false,
              canGoBack: canBack,
              canGoForward: canForward,
              sniff: sniff,
              onSubmitted: (_) {},
              onClearUrl: () {},
              onClosePage: () {},
              onToggleUa: () {},
              onBack: () {},
              onForward: () {},
              onReload: () {},
              onOpenDebug: () {},
              onOpenHistory: () {},
              onOpenDrawer: () {},
            ),
          ),
        );

    await tester.pumpWidget(bar(canBack: true, canForward: false));
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate((w) => w is IconButton && w.tooltip == '后退'),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate((w) => w is IconButton && w.tooltip == '前进'),
          )
          .onPressed,
      isNull,
    );

    await tester.pumpWidget(bar(canBack: false, canForward: true));
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate((w) => w is IconButton && w.tooltip == '后退'),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate((w) => w is IconButton && w.tooltip == '前进'),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('切到其它 Tab 后嗅探页不会继续吞掉系统返回', (tester) async {
    final controller = await bootController();
    await tester.pumpWidget(LiteDlApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('嗅探'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下载'));
    await tester.pumpAndSettle();

    // IndexedStack 会保活嗅探页；isActive=false 时 PopScope 必须放行根路由退出。
    final popScope = tester.widget<PopScope<dynamic>>(
      find.byWidgetPredicate((w) => w is PopScope, skipOffstage: false),
    );
    expect(popScope.canPop, isTrue);
  });

  testWidgets('顶栏提供「关闭页面」，空白页时置灰', (tester) async {
    final controller = await bootController();
    await tester.pumpWidget(LiteDlApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('嗅探'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('browserMoreMenuBtn')));
    await tester.pumpAndSettle();
    final closeButton = tester.widget<OutlinedButton>(
      find.byKey(const Key('browserSheetClosePageBtn')),
    );
    expect(closeButton.onPressed, isNull);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    // 启动时地址栏不显示 "about:blank"，用 hint 提示输入。
    expect(find.text('about:blank', skipOffstage: false), findsNothing);
  });

  testWidgets('地址栏清空不影响「关闭页面」可用性（判据是页面状态而非文本）', (tester) async {
    final controller = await bootController();
    final sniff = SniffController(
      gateway: controller.gateway,
      downloads: controller,
    );
    final url = TextEditingController();
    final focus = FocusNode();
    addTearDown(() {
      sniff.dispose();
      url.dispose();
      focus.dispose();
    });

    Widget bar({required bool canClosePage}) => MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(
            body: BrowserTopBar(
              urlController: url,
              urlFocusNode: focus,
              desktopUaEnabled: false,
              canClosePage: canClosePage,
              sniff: sniff,
              onSubmitted: (_) {},
              onClearUrl: () {},
              onClosePage: () {},
              onToggleUa: () {},
              onBack: () {},
              onForward: () {},
              onReload: () {},
              onOpenDebug: () {},
              onOpenHistory: () {},
              onOpenDrawer: () {},
            ),
          ),
        );

    Future<bool> isCloseEnabled() async {
      await tester.tap(find.byKey(const Key('browserMoreMenuBtn')));
      await tester.pumpAndSettle();
      final btn = tester.widget<OutlinedButton>(
        find.byKey(const Key('browserSheetClosePageBtn')),
      );
      final enabled = btn.onPressed != null;
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      return enabled;
    }

    // 已加载过页面，但用户清空了地址准备重输：关闭仍必须可点。
    await tester.pumpWidget(bar(canClosePage: true));
    expect(url.text, isEmpty);
    expect(await isCloseEnabled(), isTrue);

    // 未加载任何页面：置灰。
    await tester.pumpWidget(bar(canClosePage: false));
    expect(await isCloseEnabled(), isFalse);
  });

  testWidgets('地址栏仅首次获焦全选，获焦后单击可精准定位光标', (tester) async {
    final controller = await bootController();
    final sniff = SniffController(
      gateway: controller.gateway,
      downloads: controller,
    );
    final url = TextEditingController(text: 'https://example.com/watch/video123');
    final focus = FocusNode();
    addTearDown(() {
      sniff.dispose();
      url.dispose();
      focus.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: BrowserTopBar(
            urlController: url,
            urlFocusNode: focus,
            desktopUaEnabled: false,
            canClosePage: true,
            sniff: sniff,
            onSubmitted: (_) {},
            onClearUrl: () {},
            onClosePage: () {},
            onToggleUa: () {},
            onBack: () {},
            onForward: () {},
            onReload: () {},
            onOpenDebug: () {},
            onOpenHistory: () {},
            onOpenDrawer: () {},
          ),
        ),
      ),
    );

    final fieldFinder = find.byType(TextField);

    // 首次点击获焦（失焦 -> 获焦）：应自动全选。
    await tester.tap(fieldFinder);
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    expect(url.selection, TextSelection(baseOffset: 0, extentOffset: url.text.length));

    await tester.pump(const Duration(milliseconds: 500));

    // 已获焦状态下单击文字位置 1：应取消全选并折叠到点击附近。
    final rect = tester.getRect(fieldFinder);
    await tester.tapAt(Offset(rect.left + 40, rect.center.dy));
    await tester.pump();
    expect(url.selection.isCollapsed, isTrue);
    final firstOffset = url.selection.baseOffset;
    expect(firstOffset, greaterThan(0));
    expect(firstOffset, lessThan(url.text.length));

    await tester.pump(const Duration(milliseconds: 500));

    // 已获焦状态下单击更靠右的文字位置 2：光标应随之右移。
    await tester.tapAt(Offset(rect.left + 120, rect.center.dy));
    await tester.pump();
    expect(url.selection.isCollapsed, isTrue);
    expect(url.selection.baseOffset, greaterThan(firstOffset));

    // 失焦后再次点击：应重新全选。
    focus.unfocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(fieldFinder);
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    expect(url.selection, TextSelection(baseOffset: 0, extentOffset: url.text.length));
  });
}
