import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/player/player_seek_gesture.dart';

const Key _layerKey = Key('swipeSeekLayer');

Future<List<Duration>> _pumpLayer(WidgetTester tester) async {
  final seeks = <Duration>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 400,
            height: 300,
            child: PlayerSwipeSeekLayer(
              gestureKey: _layerKey,
              position: const Duration(seconds: 30),
              duration: const Duration(minutes: 2),
              enabled: true,
              onSeekCommit: seeks.add,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ),
    ),
  );
  return seeks;
}

/// 分步移动：更接近真实手势的连续 move 事件，便于观察竞技场按主轴判定。
Future<void> _swipe(WidgetTester tester, List<Offset> steps) async {
  final gesture = await tester.startGesture(tester.getCenter(find.byKey(_layerKey)));
  for (final step in steps) {
    await gesture.moveBy(step);
    await tester.pump();
  }
  await gesture.up();
  await tester.pump();
}

void main() {
  testWidgets('纵向滑动不触发进度跳转', (tester) async {
    final seeks = await _pumpLayer(tester);
    await _swipe(tester, List.filled(8, const Offset(0, -30)));
    expect(seeks, isEmpty);
  });

  testWidgets('斜向但纵向为主的滑动也不触发', (tester) async {
    final seeks = await _pumpLayer(tester);
    await _swipe(tester, List.filled(8, const Offset(2, -30)));
    expect(seeks, isEmpty);
  });

  testWidgets('横向滑动仍然提交 seek', (tester) async {
    final seeks = await _pumpLayer(tester);
    await _swipe(tester, List.filled(8, const Offset(24, 0)));
    expect(seeks, hasLength(1));
    expect(seeks.single, greaterThan(const Duration(seconds: 30)));
  });
}
