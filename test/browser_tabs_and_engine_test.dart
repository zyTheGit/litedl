import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/browser_empty_state.dart';
import 'package:litedl/features/browser/browser_page.dart';
import 'package:litedl/features/browser/webview_unavailable.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/search_engine_icon.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

Future<DownloadsController> _setupController() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppSettingsStore.create();
  final controller = DownloadsController(
    gateway: FakeDownloadEngineGateway(),
    settingsStore: store,
  );
  await controller.init();
  return controller;
}

Future<void> _pumpBrowser(
  WidgetTester tester,
  DownloadsController controller,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(Brightness.dark),
      home: Scaffold(body: BrowserPage(controller: controller)),
    ),
  );
  await tester.pumpAndSettle();
}

String _addressText(WidgetTester tester) {
  return tester.widget<TextField>(find.byType(TextField)).controller!.text;
}

Future<void> _submit(WidgetTester tester, String raw) async {
  await tester.enterText(find.byType(TextField), raw);
  await tester.testTextInput.receiveAction(TextInputAction.go);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'BrowserPage creates, isolates, switches and closes multiple tabs',
    (tester) async {
      final controller = await _setupController();
      addTearDown(controller.dispose);
      await _pumpBrowser(tester, controller);

      expect(find.byKey(const Key('browserTabsBtn')), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'example.com/a');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(find.byType(WebViewUnavailable), findsOneWidget);
      expect(_addressText(tester), contains('example.com/a'));

      await tester.tap(find.byKey(const Key('browserTabsBtn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('appBottomSheetHandle')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('appBottomSheetShell'))).height,
        closeTo(600 * 0.86, 1),
      );
      expect(find.byKey(const ValueKey('browserTabRow_tab_1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('newBrowserTabBtn')));
      await tester.pumpAndSettle();

      expect(find.byType(BrowserEmptyState), findsOneWidget);
      expect(_addressText(tester), isEmpty);
      expect(find.byKey(const ValueKey('newBrowserTabBtn')), findsNothing);

      await tester.enterText(find.byType(TextField), 'example.com/b');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(_addressText(tester), contains('example.com/b'));

      await tester.tap(find.byKey(const Key('browserTabsBtn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('browserTabRow_tab_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('browserTabRow_tab_2')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('browserTabRow_tab_1')));
      await tester.pumpAndSettle();
      expect(_addressText(tester), contains('example.com/a'));
      expect(find.byType(WebViewUnavailable), findsOneWidget);

      await tester.tap(find.byKey(const Key('browserTabsBtn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('browserTabRow_tab_2')));
      await tester.pumpAndSettle();
      expect(_addressText(tester), contains('example.com/b'));
      final tab2Element = tester.element(
        find.byKey(const ValueKey('browserTabContent_tab_2')),
      );

      await tester.tap(find.byKey(const Key('browserTabsBtn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('browserTabClose_tab_1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('browserTabRow_tab_1')), findsNothing);
      expect(find.byKey(const ValueKey('browserTabRow_tab_2')), findsOneWidget);
      expect(
        identical(
          tab2Element,
          tester.element(find.byKey(const ValueKey('browserTabContent_tab_2'))),
        ),
        isTrue,
      );
      await tester.tap(find.byKey(const Key('tabsSheetCloseBtn')));
      await tester.pumpAndSettle();
      expect(_addressText(tester), contains('example.com/b'));
      expect(find.byType(WebViewUnavailable), findsOneWidget);

      await tester.tap(find.byKey(const Key('browserTabsBtn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('browserTabClose_tab_2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('tabsSheetCloseBtn')));
      await tester.pumpAndSettle();
      expect(find.byType(BrowserEmptyState), findsOneWidget);
      expect(_addressText(tester), isEmpty);
    },
  );

  testWidgets('focused address bar switches engine via dropdown and searches', (
    tester,
  ) async {
    final controller = await _setupController();
    addTearDown(controller.dispose);
    await _pumpBrowser(tester, controller);

    expect(find.byKey(const Key('searchEngineDropdownBtn')), findsNothing);
    await tester.tap(find.byKey(const Key('emptyFocusUrlBtn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('searchEngineDropdownBtn')), findsOneWidget);
    expect(find.byKey(const Key('searchEngineTriggerIcon')), findsOneWidget);
    expect(find.byTooltip('后退'), findsNothing);

    await tester.tap(find.byKey(const Key('searchEngineDropdownBtn')));
    await tester.pumpAndSettle();
    for (final mode in SearchEngineMode.values) {
      expect(
        find.byKey(ValueKey('searchEngineOption_${mode.wire}')),
        findsOneWidget,
      );
    }
    expect(find.byType(SearchEngineIcon), findsNWidgets(6));
    await tester.tap(
      find.byKey(const ValueKey('searchEngineOption_duckduckgo')),
    );
    await tester.pumpAndSettle();

    expect(controller.searchEngine.mode, SearchEngineMode.duckduckgo);
    expect(
      find.byKey(const ValueKey('searchEngineOption_duckduckgo')),
      findsNothing,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
    expect(find.text('DDG'), findsOneWidget);

    await _submit(tester, 'flutter test');
    expect(
      _addressText(tester),
      startsWith(SearchEngineConfig.duckDuckGoPrefix),
    );
    expect(_addressText(tester), contains('flutter%20test'));
  });

  testWidgets('engine dropdown barrier closes without changing engine', (
    tester,
  ) async {
    final controller = await _setupController();
    addTearDown(controller.dispose);
    await _pumpBrowser(tester, controller);

    await tester.tap(find.byKey(const Key('emptyFocusUrlBtn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('searchEngineDropdownBtn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('searchEngineOption_bing')),
      findsOneWidget,
    );

    await tester.tapAt(const Offset(700, 400));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('searchEngineOption_bing')), findsNothing);
    expect(controller.searchEngine.mode, SearchEngineMode.google);
  });

  testWidgets('下拉自定义选项打开新增搜索引擎弹框，校验后保存名称/默认图标/模板并持久化', (tester) async {
    final controller = await _setupController();
    addTearDown(controller.dispose);
    await _pumpBrowser(tester, controller);

    await tester.tap(find.byKey(const Key('emptyFocusUrlBtn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('searchEngineDropdownBtn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('searchEngineOption_custom')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('customSearchEngineDialog')), findsOneWidget);
    expect(find.text('新增搜索引擎'), findsOneWidget);
    // 未上传图标时使用默认图标兜底。
    expect(find.byKey(const Key('customEngineDefaultIcon')), findsOneWidget);
    expect(find.byKey(const Key('customEngineIconImage')), findsNothing);

    // 非法地址被拦截并提示，不关闭弹框。
    await tester.enterText(
      find.byKey(const Key('customEngineUrlInput')),
      'not-a-url',
    );
    await tester.tap(find.byKey(const Key('saveCustomEngineBtn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customEngineError')), findsOneWidget);
    expect(find.byKey(const Key('customSearchEngineDialog')), findsOneWidget);
    expect(controller.searchEngine.mode, SearchEngineMode.google);

    await tester.enterText(
      find.byKey(const Key('customEngineNameInput')),
      '搜狗',
    );
    await tester.enterText(
      find.byKey(const Key('customEngineUrlInput')),
      'https://search.example.org/?q={query}',
    );
    await tester.tap(find.byKey(const Key('saveCustomEngineBtn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('customSearchEngineDialog')), findsNothing);
    expect(controller.searchEngine.mode, SearchEngineMode.custom);
    expect(controller.searchEngine.customName, '搜狗');
    expect(
      controller.searchEngine.customTemplate,
      'https://search.example.org/?q={query}',
    );
    expect(controller.searchEngine.customIconPath, '');
    expect(find.text('搜狗'), findsOneWidget);
    expect(
      tester
          .widget<SearchEngineIcon>(
            find.byKey(const Key('searchEngineTriggerIcon')),
          )
          .config
          .customIconPath,
      isEmpty,
    );

    // 写入 SharedPreferences 后可被新实例读回。
    final reloaded = await AppSettingsStore.create();
    expect(reloaded.loadSearchEngine(), controller.searchEngine);

    // 再次选择自定义进入编辑态，取消不改动已有配置。
    await tester.tap(find.byKey(const Key('searchEngineDropdownBtn')));
    await tester.pumpAndSettle();
    expect(find.text('搜狗'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('searchEngineOption_custom')));
    await tester.pumpAndSettle();
    expect(find.text('编辑搜索引擎'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('customEngineNameInput')),
      '新搜狗',
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customSearchEngineDialog')), findsNothing);
    expect(controller.searchEngine.customName, '搜狗');

    // 自定义引擎下用关键词搜索应走保存的模板。
    await _submit(tester, '天气');
    expect(_addressText(tester), startsWith('https://search.example.org/?q='));
  });

  testWidgets('opening tab overview unfocuses the address bar', (tester) async {
    final controller = await _setupController();
    addTearDown(controller.dispose);
    await _pumpBrowser(tester, controller);

    await tester.tap(find.byKey(const Key('emptyFocusUrlBtn')));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode!.hasFocus, isTrue);

    await tester.tap(find.byKey(const Key('browserTabsBtn')));
    await tester.pumpAndSettle();
    expect(field.focusNode!.hasFocus, isFalse);
    expect(find.byKey(const Key('tabsSheetCloseBtn')), findsOneWidget);
    // 只有空白新标签页时收起列表，改为空占位图。
    expect(
      find.byKey(const Key('browserTabsEmptyPlaceholder')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('browserTabRow_tab_1')), findsNothing);
    expect(find.text('新标签页'), findsNothing);
    expect(find.text('空白页'), findsNothing);
    expect(find.text('0'), findsNothing);

    await tester.tap(find.byKey(const Key('tabsSheetCloseBtn')));
    await tester.pumpAndSettle();
    await _submit(tester, 'example.com/a');
    await tester.tap(find.byKey(const Key('browserTabsBtn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('browserTabsEmptyPlaceholder')), findsNothing);
    expect(find.byKey(const ValueKey('browserTabRow_tab_1')), findsOneWidget);
    expect(find.text('新标签页'), findsNothing);
    expect(find.text('空白页'), findsNothing);
  });
}
