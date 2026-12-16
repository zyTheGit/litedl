import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/browser_history_entry.dart';
import 'package:litedl/core/storage/browser_history_log.dart';
import 'package:litedl/features/browser/browser_history_sheet.dart';

void main() {
  Future<void> pumpPanel(
    WidgetTester tester, {
    required BrowserHistoryLog history,
    ValueChanged<String>? onOpen,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrowserHistoryPanel(
            history: history,
            onOpen: onOpen ?? (_) {},
          ),
        ),
      ),
    );
  }

  BrowserHistoryLog seeded() {
    return BrowserHistoryLog(
      initial: [
        BrowserHistoryEntry(
          url: 'https://m.baidu.com/',
          title: '百度一下',
          visitedAt: DateTime.now().millisecondsSinceEpoch,
        ),
        BrowserHistoryEntry(
          url: 'https://m.sm.cn/',
          title: '',
          visitedAt: DateTime.now().millisecondsSinceEpoch - 3600 * 1000,
        ),
      ],
    );
  }

  testWidgets('空态显示引导文案，清空按钮不可用', (tester) async {
    await pumpPanel(tester, history: BrowserHistoryLog());

    expect(find.text('浏览记录 (0)'), findsOneWidget);
    expect(find.textContaining('还没有浏览记录'), findsOneWidget);

    final clear = tester.widget<TextButton>(find.widgetWithText(TextButton, '清空'));
    expect(clear.onPressed, isNull);
  });

  testWidgets('列表展示标题与域名，标题缺失时退回域名', (tester) async {
    await pumpPanel(tester, history: seeded());

    expect(find.text('浏览记录 (2)'), findsOneWidget);
    expect(find.text('百度一下'), findsOneWidget);
    // 第二条无标题，回落为域名。
    expect(find.text('m.sm.cn'), findsOneWidget);
  });

  testWidgets('点击条目回调对应 URL', (tester) async {
    final opened = <String>[];
    await pumpPanel(tester, history: seeded(), onOpen: opened.add);

    await tester.tap(find.text('百度一下'));
    expect(opened, ['https://m.baidu.com/']);
  });

  testWidgets('删除单条与整体清空都会即时刷新列表', (tester) async {
    final history = seeded();
    await pumpPanel(tester, history: history);

    await tester.tap(find.byTooltip('删除该记录').first);
    await tester.pumpAndSettle();
    expect(find.text('浏览记录 (1)'), findsOneWidget);
    expect(history.length, 1);

    await tester.tap(find.widgetWithText(TextButton, '清空'));
    await tester.pumpAndSettle();
    expect(find.text('浏览记录 (0)'), findsOneWidget);
    expect(history.isEmpty, isTrue);
  });

  testWidgets('showBrowserHistorySheet 使用统一 86% 高度与顶部下滑方块', (tester) async {
    final history = seeded();
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showBrowserHistorySheet(
                context,
                history: history,
                onOpen: (url) => opened = url,
              ),
              child: const Text('open history'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open history'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('appBottomSheetHandle')), findsOneWidget);
    final shellSize =
        tester.getSize(find.byKey(const Key('appBottomSheetShell')));
    expect(shellSize.height, closeTo(600 * 0.86, 1));

    await tester.tap(find.text('百度一下'));
    await tester.pumpAndSettle();
    expect(opened, 'https://m.baidu.com/');
    expect(find.byKey(const Key('appBottomSheetShell')), findsNothing);
  });
}
