import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/settings/filter_rule_section.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_toggle.dart';

/// 以最小状态容器模拟 DownloadsController 的规则列表行为。
class _Harness extends StatefulWidget {
  const _Harness({required this.initial});

  final List<FilterRule> initial;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late List<FilterRule> rules = List<FilterRule>.from(widget.initial);
  final input = TextEditingController();
  final added = <String>[];

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(
        body: FilterRuleSection(
          title: '排除关键字（黑名单）',
          hintText: '添加排除词',
          emptyHint: '暂无排除规则，命中即屏蔽',
          rules: rules,
          inputController: input,
          onAdd: (kw) {
            if (kw.trim().isEmpty) return;
            added.add(kw.trim());
            setState(() {
              rules = [
                ...rules,
                FilterRule(
                  id: 'n${rules.length}',
                  keyword: kw.trim(),
                  enabled: true,
                ),
              ];
            });
            input.clear();
          },
          onToggle: (id) => setState(() {
            rules = rules
                .map((r) => r.id == id ? r.copyWith(enabled: !r.enabled) : r)
                .toList();
          }),
          onDelete: (id) => setState(() {
            rules = rules.where((r) => r.id != id).toList();
          }),
        ),
      ),
    );
  }
}

void main() {
  const rules = [
    FilterRule(id: 'a', keyword: 'ad', enabled: true),
    FilterRule(id: 'b', keyword: 'preview', enabled: false),
  ];

  testWidgets('空列表展示提示文案且不显示计数', (tester) async {
    await tester.pumpWidget(const _Harness(initial: []));
    await tester.pumpAndSettle();

    expect(find.text('暂无排除规则，命中即屏蔽'), findsOneWidget);
    expect(find.textContaining('启用'), findsNothing);
    expect(find.byType(AppToggle), findsNothing);
  });

  testWidgets('规则行渲染关键字与启用计数', (tester) async {
    await tester.pumpWidget(const _Harness(initial: rules));
    await tester.pumpAndSettle();

    expect(find.text('ad'), findsOneWidget);
    expect(find.text('preview'), findsOneWidget);
    expect(find.text('2 条 · 1 启用'), findsOneWidget);
    expect(find.byType(AppToggle), findsNWidgets(2));
  });

  testWidgets('规则超过三条时默认折叠并可展开和收起', (tester) async {
    final manyRules = List.generate(
      5,
      (i) => FilterRule(id: '$i', keyword: 'rule-$i', enabled: true),
    );
    await tester.pumpWidget(_Harness(initial: manyRules));
    await tester.pumpAndSettle();

    expect(find.text('rule-0'), findsOneWidget);
    expect(find.text('rule-2'), findsOneWidget);
    expect(find.text('rule-3'), findsNothing);
    await tester.tap(find.text('展开其余 2 条'));
    await tester.pumpAndSettle();
    expect(find.text('rule-4'), findsOneWidget);
    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(find.text('rule-3'), findsNothing);
  });

  testWidgets('点击开关切换启用状态并刷新计数', (tester) async {
    await tester.pumpWidget(const _Harness(initial: rules));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppToggle).last); // preview: off -> on
    await tester.pumpAndSettle();

    expect(find.text('2 条 · 2 启用'), findsOneWidget);
  });

  testWidgets('删除按钮移除对应规则', (tester) async {
    await tester.pumpWidget(const _Harness(initial: rules));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('删除规则').first);
    await tester.pumpAndSettle();

    expect(find.text('ad'), findsNothing);
    expect(find.text('1 条 · 0 启用'), findsOneWidget);
  });

  testWidgets('提交输入框或点击添加都会写入新规则', (tester) async {
    await tester.pumpWidget(const _Harness(initial: []));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '1080');
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(find.text('1080'), findsOneWidget);
    expect(find.text('1 条 · 1 启用'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'master');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('master'), findsOneWidget);
    expect(find.text('2 条 · 2 启用'), findsOneWidget);
  });
}
