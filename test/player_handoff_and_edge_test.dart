import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/player/inline_video_preview.dart';
import 'package:litedl/features/player/player_seek_gesture.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/features/player/video_player_page.dart';
import 'package:litedl/shared/theme/app_theme.dart';

const _playerChannel = MethodChannel('com.litedl.app/player');

class _HandoffPlayer implements PreviewPlayer {
  _HandoffPlayer() : _state = ValueNotifier(const PreviewPlayerValue());

  final ValueNotifier<PreviewPlayerValue> _state;
  int initializeCount = 0;
  int disposeCount = 0;
  final List<Duration> seeks = [];

  @override
  ValueListenable<PreviewPlayerValue> get state => _state;

  @override
  Future<void> initialize() async {
    initializeCount++;
    _state.value = _state.value.copyWith(
      initialized: true,
      duration: const Duration(minutes: 3),
      position: const Duration(seconds: 25),
      playbackSpeed: 1.0,
      volume: 1.0,
    );
  }

  @override
  Future<void> play() async {
    _state.value = _state.value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    _state.value = _state.value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    seeks.add(position);
    _state.value = _state.value.copyWith(position: position);
  }

  @override
  Future<void> setVolume(double volume) async {
    _state.value = _state.value.copyWith(volume: volume);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    _state.value = _state.value.copyWith(playbackSpeed: speed);
  }

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  @override
  Widget buildView({
    BoxFit fit = BoxFit.contain,
    double? aspectRatioOverride,
  }) =>
      const ColoredBox(key: Key('activeVideoSurface'), color: Colors.black);

  @override
  Future<void> dispose() async {
    disposeCount++;
    _state.dispose();
  }
}

Future<void> _dragFrom(
  WidgetTester tester,
  Offset start,
  List<Offset> steps,
) async {
  final gesture = await tester.startGesture(start);
  for (final step in steps) {
    await gesture.moveBy(step);
    await tester.pump();
  }
  await gesture.up();
  await tester.pump();
}

void main() {
  final deviceCalls = <MethodCall>[];

  setUp(() {
    deviceCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_playerChannel, (call) async {
      deviceCalls.add(call);
      return switch (call.method) {
        'getBrightness' => 0.4,
        'getVolume' => 0.5,
        _ => null,
      };
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_playerChannel, null);
  });

  testWidgets('顶部与底部边缘纵向滑动不触发亮度或音量调节', (tester) async {
    final player = _HandoffPlayer();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: VideoPlayerPage(
          source: '/data/video.mp4',
          title: '边缘保护',
          previewBuilder: (_, {Map<String, String> headers = const {}}) => player,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // 默认测试视口 800×600：右侧顶部下拉（模拟拉系统状态栏，含快速跨过 slop 的大幅移动）
    await _dragFrom(
      tester,
      const Offset(680, 10),
      const [Offset(0, 60), Offset(0, 80), Offset(0, 80)],
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('volumeHud')), findsNothing);
    expect(deviceCalls.where((c) => c.method == 'setVolume'), isEmpty);

    // 左侧顶部下拉也不应触发亮度
    await _dragFrom(
      tester,
      const Offset(120, 12),
      const [Offset(0, 60), Offset(0, 80)],
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('brightnessHud')), findsNothing);
    expect(deviceCalls.where((c) => c.method == 'setBrightness'), isEmpty);

    // 底部边缘上滑（模拟系统导航手势）也不应触发音量
    await _dragFrom(
      tester,
      const Offset(680, 588),
      const [Offset(0, -60), Offset(0, -60)],
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('volumeHud')), findsNothing);
    expect(deviceCalls.where((c) => c.method == 'setVolume'), isEmpty);

    // 屏幕中部右侧下滑仍正常调节音量
    await _dragFrom(
      tester,
      const Offset(680, 300),
      List.filled(6, const Offset(0, -20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('volumeHud')), findsOneWidget);
    expect(deviceCalls.where((c) => c.method == 'setVolume'), isNotEmpty);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('PlayerSwipeSeekLayer supports custom edge exclusion thresholds', (tester) async {
    var starts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 300,
            child: PlayerSwipeSeekLayer(
              position: Duration.zero,
              duration: const Duration(minutes: 1),
              enabled: true,
              verticalEdgeExclusionTop: 40,
              verticalEdgeExclusionBottom: 30,
              onSeekCommit: (_) {},
              onVerticalDragStart: (_) => starts++,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ),
    );

    await _dragFrom(tester, const Offset(200, 20), const [Offset(0, 50)]);
    await _dragFrom(tester, const Offset(200, 285), const [Offset(0, -50)]);
    expect(starts, 0);

    await _dragFrom(tester, const Offset(200, 150), const [Offset(0, -50)]);
    expect(starts, 1);
  });

  testWidgets('InlineVideoPreview 切换全屏复用已初始化播放器且不重新加载转圈', (tester) async {
    final player = _HandoffPlayer();
    var created = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: InlineVideoPreview(
            url: 'https://cdn.example.org/video.m3u8',
            title: '无缝全屏',
            builder: (_, {Map<String, String> headers = const {}}) {
              created++;
              return player;
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(created, 1);
    expect(player.initializeCount, 1);
    expect(find.byKey(const Key('activeVideoSurface')), findsOneWidget);

    await tester.tap(find.byTooltip('全屏播放'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // 全屏首帧即渲染视频画面，不出现加载转圈，且不重复创建或重新 initialize
    expect(find.byType(VideoPlayerPage), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byKey(const Key('activeVideoSurface')), findsOneWidget);
    expect(created, 1);
    expect(player.initializeCount, 1);
    expect(player.seeks, isEmpty);
    expect(player.disposeCount, 0);

    // 退出全屏后控制器交回小屏预览，不销毁且恢复暂停态
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    expect(find.byType(VideoPlayerPage), findsNothing);
    expect(find.byType(InlineVideoPreview), findsOneWidget);
    expect(player.disposeCount, 0);
    expect(player.state.value.isPlaying, isFalse);

    // 销毁小屏预览时仅销毁一次
    await tester.pumpWidget(const SizedBox());
    expect(player.disposeCount, 1);
  });
}
