import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/settings/storage_maintenance_section.dart';
import 'package:litedl/shared/theme/app_theme.dart';

void main() {
  Widget wrap({
    required int historyCount,
    required Future<void> Function() onClear,
    Future<int> Function()? loadCacheBytes,
    int refreshToken = 0,
  }) {
    return MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(
        body: StorageMaintenanceSection(
          historyCount: historyCount,
          loadCacheBytes: loadCacheBytes ?? () async => 0,
          onClear: onClear,
          refreshToken: refreshToken,
        ),
      ),
    );
  }

  testWidgets('副标题展示浏览记录条数与网页缓存占用', (tester) async {
    await tester.pumpWidget(wrap(
      historyCount: 12,
      onClear: () async {},
      loadCacheBytes: () async => 5 * 1024 * 1024,
    ));
    await tester.pumpAndSettle();
    expect(find.text('网页缓存 5.0 MB · 浏览记录 12 条'), findsOneWidget);
  });

  testWidgets('确认后执行清理、刷新缓存占用并提示成功', (tester) async {
    var cleared = 0;
    var loadCalls = 0;
    await tester.pumpWidget(wrap(
      historyCount: 3,
      loadCacheBytes: () async => loadCalls++ == 0 ? 2048 : 0,
      onClear: () async => cleared++,
    ));
    await tester.pumpAndSettle();
    expect(find.text('网页缓存 2 KB · 浏览记录 3 条'), findsOneWidget);

    await tester.tap(find.byKey(const Key('clearBrowserDataBtn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('清空 3 条浏览记录'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '清除'));
    await tester.pumpAndSettle();

    expect(cleared, 1);
    expect(find.text('已清除网页缓存与浏览记录'), findsOneWidget);
    expect(find.text('网页缓存 0 B · 浏览记录 3 条'), findsOneWidget);
  });

  testWidgets('取消不执行清理', (tester) async {
    var cleared = 0;
    await tester.pumpWidget(wrap(
      historyCount: 3,
      onClear: () async => cleared++,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('clearBrowserDataBtn')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();

    expect(cleared, 0);
    expect(find.text('已清除网页缓存与浏览记录'), findsNothing);
  });

  testWidgets('清理抛错时给出失败提示，不报成功', (tester) async {
    await tester.pumpWidget(wrap(
      historyCount: 0,
      onClear: () async => throw StateError('no platform'),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('clearBrowserDataBtn')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '清除'));
    await tester.pumpAndSettle();

    expect(find.text('清除失败，请稍后重试'), findsOneWidget);
    expect(find.text('已清除网页缓存与浏览记录'), findsNothing);
  });

  testWidgets('refreshToken 变化时重新测量最新缓存并在单次清除后归零', (tester) async {
    var reportedBytes = 400 * 1024;
    await tester.pumpWidget(wrap(
      historyCount: 2,
      loadCacheBytes: () async => reportedBytes,
      onClear: () async => reportedBytes = 0,
      refreshToken: 0,
    ));
    await tester.pumpAndSettle();
    expect(find.text('网页缓存 400 KB · 浏览记录 2 条'), findsOneWidget);

    reportedBytes = 30 * 1024 * 1024;
    await tester.pumpWidget(wrap(
      historyCount: 2,
      loadCacheBytes: () async => reportedBytes,
      onClear: () async => reportedBytes = 0,
      refreshToken: 1,
    ));
    await tester.pumpAndSettle();
    expect(find.text('网页缓存 30.0 MB · 浏览记录 2 条'), findsOneWidget);

    await tester.tap(find.byKey(const Key('clearBrowserDataBtn')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '清除'));
    await tester.pumpAndSettle();

    expect(find.text('网页缓存 0 B · 浏览记录 2 条'), findsOneWidget);
  });
}
