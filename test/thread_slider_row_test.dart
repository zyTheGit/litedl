import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/settings/thread_slider_row.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

void main() {
  testWidgets('ThreadSliderRow previews live thread count, emits haptic ticks, and commits on drag end',
      (tester) async {
    final committed = <int>[];
    final ticks = <(int value, bool major)>[];

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              var current = committed.isEmpty ? 8 : committed.last;
              return ThreadSliderRow(
                threads: current,
                onStepHaptic: (v, {required major}) => ticks.add((v, major)),
                onChanged: (v) => setState(() => committed.add(v)),
              );
            },
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('threadsSlider')), findsOneWidget);
    expect(find.text('8 线程'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('8 推荐'), findsOneWidget);
    expect(find.text('16'), findsOneWidget);
    expect(find.text('32'), findsOneWidget);

    final rect = tester.getRect(find.byKey(const Key('threadsSlider')));
    final expected8 = rect.left + 8 + (rect.width - 16) * (7 / 31);
    final expected16 = rect.left + 8 + (rect.width - 16) * (15 / 31);
    expect((tester.getCenter(find.text('8 推荐')).dx - expected8).abs(), lessThan(1.0));
    expect((tester.getCenter(find.text('16')).dx - expected16).abs(), lessThan(1.0));

    final thumbStart = Offset(expected8, rect.center.dy);
    final gesture = await tester.startGesture(thumbStart);
    await gesture.moveBy(const Offset(24, 0));
    for (var i = 0; i < 25; i++) {
      await gesture.moveBy(Offset(rect.width * 0.02, 0));
      await tester.pump();
    }

    expect(committed, isEmpty);
    expect(ticks, isNotEmpty);
    expect(ticks.any((t) => t.$2), isTrue);
    expect(find.text('8 线程'), findsNothing);

    await gesture.up();
    await tester.pumpAndSettle();

    expect(committed.length, 1);
    expect(committed.single, greaterThan(15));
    expect(find.text('${committed.single} 线程'), findsOneWidget);
  });

  testWidgets('Theme enables press ripple and AppIcon paints retry/volume/ban cleanly',
      (tester) async {
    final light = buildAppTheme(Brightness.light);
    expect(light.splashFactory, isNot(equals(NoSplash.splashFactory)));
    expect(light.outlinedButtonTheme.style?.overlayColor, isNotNull);

    await tester.pumpWidget(
      MaterialApp(
        theme: light,
        home: const Scaffold(
          body: Row(
            children: [
              AppIcon(AppIconKind.retry, size: 20),
              AppIcon(AppIconKind.volumeOn, size: 20),
              AppIcon(AppIconKind.volumeOff, size: 20),
              AppIcon(AppIconKind.ban, size: 20),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(AppIcon), findsNWidgets(4));
  });
}
