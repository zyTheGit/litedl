import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/settings/storage_maintenance_section.dart';
import 'package:litedl/shared/theme/app_theme.dart';

void main() {
  Widget wrap({
    required int historyCount,
    required Future<void> Function() onClear,
  }) {
    return MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(
        body: StorageMaintenanceSection(
          historyCount: historyCount,
          onClear: onClear,
        ),
      ),
    );
  }

  testWidgets('副标题展示浏览记录条数', (tester) async {
    await tester.pumpWidget(wrap(historyCount: 12, onClear: () async {}));
    expect(find.text('网页缓存 · 浏览记录 12 条'), findsOneWidget);
  });

  testWidgets('确认后执行清理并提示成功', (tester) async {
    var cleared = 0;
    await tester.pumpWidget(wrap(
      historyCount: 3,
      onClear: () async => cleared++,
    ));

    await tester.tap(find.byKey(const Key('clearBrowserDataBtn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('清空 3 条浏览记录'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '清除'));
    await tester.pumpAndSettle();

    expect(cleared, 1);
    expect(find.text('已清除网页缓存与浏览记录'), findsOneWidget);
  });

  testWidgets('取消不执行清理', (tester) async {
    var cleared = 0;
    await tester.pumpWidget(wrap(
      historyCount: 3,
      onClear: () async => cleared++,
    ));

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

    await tester.tap(find.byKey(const Key('clearBrowserDataBtn')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '清除'));
    await tester.pumpAndSettle();

    expect(find.text('清除失败，请稍后重试'), findsOneWidget);
    expect(find.text('已清除网页缓存与浏览记录'), findsNothing);
  });
}
