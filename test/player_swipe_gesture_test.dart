import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/player/player_seek_gesture.dart';

const Key _layerKey = Key('swipeSeekLayer');

class _VerticalEvents {
  final List<bool> starts = [];
  final List<(double, bool)> updates = [];
  int ends = 0;
}

Future<List<Duration>> _pumpLayer(
  WidgetTester tester, {
  _VerticalEvents? vertical,
}) async {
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
              onVerticalDragStart: vertical?.starts.add,
              onVerticalDragUpdate:
                  vertical == null ? null : (dy, left) => vertical.updates.add((dy, left)),
              onVerticalDragEnd:
                  vertical == null ? null : () => vertical.ends++,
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
Future<void> _swipe(
  WidgetTester tester,
  List<Offset> steps, {
  Offset? fromTopLeft,
}) async {
  final rect = tester.getRect(find.byKey(_layerKey));
  final start = fromTopLeft == null ? rect.center : rect.topLeft + fromTopLeft;
  final gesture = await tester.startGesture(start);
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

  testWidgets('左半屏纵向拖动回调为亮度（leftHalf=true）且不 seek', (tester) async {
    final vertical = _VerticalEvents();
    final seeks = await _pumpLayer(tester, vertical: vertical);
    await _swipe(
      tester,
      List.filled(6, const Offset(0, -20)),
      fromTopLeft: const Offset(80, 150),
    );
    expect(seeks, isEmpty);
    expect(vertical.starts, [true]);
    expect(vertical.updates, isNotEmpty);
    expect(vertical.updates.every((e) => e.$2), isTrue);
    expect(vertical.updates.fold<double>(0, (sum, e) => sum + e.$1) < 0, isTrue);
  });

  testWidgets('右半屏纵向拖动回调为音量（leftHalf=false）且不 seek', (tester) async {
    final vertical = _VerticalEvents();
    final seeks = await _pumpLayer(tester, vertical: vertical);
    await _swipe(
      tester,
      List.filled(6, const Offset(0, -20)),
      fromTopLeft: const Offset(300, 150),
    );
    expect(seeks, isEmpty);
    expect(vertical.starts, [false]);
    expect(vertical.updates.every((e) => !e.$2), isTrue);
  });

  testWidgets('横向拖动不触发纵向回调', (tester) async {
    final vertical = _VerticalEvents();
    await _pumpLayer(tester, vertical: vertical);
    await _swipe(tester, List.filled(8, const Offset(24, 0)));
    expect(vertical.starts, isEmpty);
    expect(vertical.updates, isEmpty);
  });
}
