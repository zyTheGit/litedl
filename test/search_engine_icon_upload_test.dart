import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/gateway/search_engine_icon_gateway.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/custom_search_engine_dialog.dart';
import 'package:litedl/features/settings/search_engine_row.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';
import 'package:litedl/shared/widgets/search_engine_icon.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _pngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

File _tempPng() {
  final dir = Directory.systemTemp.createTempSync('litedl_icon_test_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  final file = File('${dir.path}/engine_icon.png');
  file.writeAsBytesSync(base64Decode(_pngBase64));
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('SearchEngineIcon 优先显示上传图片，未上传或文件缺失回退 globe', (tester) async {
    final png = _tempPng();
    final configs = [
      const SearchEngineConfig(mode: SearchEngineMode.custom),
      const SearchEngineConfig(
        mode: SearchEngineMode.custom,
        customIconPath: 'Z:/missing/litedl_icon.png',
      ),
      SearchEngineConfig(
        mode: SearchEngineMode.custom,
        customIconPath: png.path,
      ),
    ];

    for (final config in configs) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(body: SearchEngineIcon(config: config, size: 24)),
        ),
      );
      final hasImage = config.customIconPath == png.path;
      expect(
        find.descendant(
          of: find.byType(SearchEngineIcon),
          matching: find.byType(Image),
        ),
        hasImage ? findsOneWidget : findsNothing,
      );
      if (!hasImage) {
        final icon = tester.widget<AppIcon>(find.byType(AppIcon));
        expect(icon.kind, AppIconKind.globe);
      }
    }
  });

  testWidgets('自定义搜索引擎弹框支持上传、预览、恢复默认图标', (tester) async {
    final png = _tempPng();
    SearchEngineConfig? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showCustomSearchEngineDialog(
                  context,
                  initial: const SearchEngineConfig(
                    mode: SearchEngineMode.custom,
                    customTemplate: 'https://search.example/?q={query}',
                    customName: '示例',
                  ),
                  pickIcon: () async => png.path,
                );
              },
              child: const Text('open dialog'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open dialog'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customEngineDefaultIcon')), findsOneWidget);
    await tester.tap(find.byKey(const Key('pickCustomEngineIconBtn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customEngineIconImage')), findsOneWidget);
    await tester.tap(find.byKey(const Key('saveCustomEngineBtn')));
    await tester.pumpAndSettle();
    expect(result?.customIconPath, png.path);

    result = null;
    await tester.tap(find.text('open dialog'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    await tester.tap(find.byKey(const Key('pickCustomEngineIconBtn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('resetCustomEngineIconBtn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customEngineDefaultIcon')), findsOneWidget);
    expect(find.byKey(const Key('customEngineIconImage')), findsNothing);
    await tester.tap(find.byKey(const Key('saveCustomEngineBtn')));
    await tester.pumpAndSettle();
    expect(result?.customIconPath, '');
  });

  testWidgets('选择图片异常时提示错误且不关闭弹框', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showCustomSearchEngineDialog(
                context,
                initial: const SearchEngineConfig(
                  mode: SearchEngineMode.custom,
                ),
                pickIcon: () async => throw StateError('pick failed'),
              ),
              child: const Text('open dialog'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open dialog'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pickCustomEngineIconBtn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customEngineIconError')), findsOneWidget);
    expect(find.byKey(const Key('customSearchEngineDialog')), findsOneWidget);
  });

  testWidgets('默认搜索引擎行始终保留自定义入口，点击进入编辑并保存上传图标', (tester) async {
    final png = _tempPng();
    SearchEngineConfig? changed;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: SearchEngineRow(
            config: const SearchEngineConfig(
              mode: SearchEngineMode.custom,
              customTemplate: 'https://search.example/?q={query}',
              customName: '搜狗',
            ),
            pickIcon: () async => png.path,
            onChanged: (value) => changed = value,
          ),
        ),
      ),
    );

    expect(find.text('自定义'), findsOneWidget);
    await tester.tap(find.text('自定义'));
    await tester.pumpAndSettle();
    expect(find.text('编辑搜索引擎'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pickCustomEngineIconBtn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('saveCustomEngineBtn')));
    await tester.pumpAndSettle();
    expect(changed?.customName, '搜狗');
    expect(changed?.customIconPath, png.path);
  });

  test('AppSettingsStore 持久化自定义图标本地路径', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppSettingsStore.create();
    const config = SearchEngineConfig(
      mode: SearchEngineMode.custom,
      customTemplate: 'https://search.example/?q={query}',
      customName: '搜狗',
      customIconPath:
          '/data/user/0/com.litedl.app/files/search_engine_icons/a.png',
    );
    await store.saveSearchEngine(config);
    final reloaded = await AppSettingsStore.create();
    expect(reloaded.loadSearchEngine(), config);
  });

  testWidgets('pickSearchEngineIcon 通过引擎通道选择本地图标并归一化结果', (tester) async {
    const channel = MethodChannel('com.litedl.app/engine');
    final calls = <String>[];
    var response = ' /tmp/icon.png ';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return response;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    expect(await pickSearchEngineIcon(), '/tmp/icon.png');
    response = '';
    expect(await pickSearchEngineIcon(), isNull);
    expect(calls, ['pickSearchEngineIcon', 'pickSearchEngineIcon']);
  });
}
