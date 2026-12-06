import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/player/inline_video_preview.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/features/player/video_player_page.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 无原生依赖的假播放器：记录调用、驱动状态。
class FakePreviewPlayer implements PreviewPlayer {
  FakePreviewPlayer({PreviewPlayerValue initial = const PreviewPlayerValue()}) {
    _state = ValueNotifier(initial);
  }

  late final ValueNotifier<PreviewPlayerValue> _state;

  final List<String> calls = [];
  final List<Duration> seeks = [];
  final List<double> speeds = [];
  final List<double> volumes = [];
  int initializeCount = 0;
  String? initializeError;

  @override
  ValueListenable<PreviewPlayerValue> get state => _state;

  Future<void> setInitialized(
    PreviewPlayerValue Function(PreviewPlayerValue) change,
  ) async {
    _state.value = change(_state.value);
  }

  @override
  Future<void> initialize() async {
    initializeCount++;
    if (initializeError != null) {
      _state.value = _state.value.copyWith(error: initializeError!);
      throw Exception(initializeError);
    }
    _state.value = _state.value.copyWith(
      initialized: true,
      duration: const Duration(minutes: 2, seconds: 30),
      playbackSpeed: 1.0,
      volume: 1.0,
    );
  }

  @override
  Future<void> play() async {
    calls.add('play');
    final v = _state.value;
    if (v.initialized) {
      _state.value = v.copyWith(isPlaying: true);
    }
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    final v = _state.value;
    if (v.initialized) {
      _state.value = v.copyWith(isPlaying: false);
    }
  }

  @override
  Future<void> seekTo(Duration position) async {
    seeks.add(position);
    _state.value = _state.value.copyWith(position: position);
  }

  @override
  Future<void> setVolume(double volume) async {
    volumes.add(volume);
    _state.value = _state.value.copyWith(volume: volume);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    speeds.add(speed);
    _state.value = _state.value.copyWith(playbackSpeed: speed);
  }

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _state.removeListener(listener);

  @override
  Widget buildView() => const ColoredBox(color: Color(0xFF000000));

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    _state.dispose();
  }
}

PreviewPlayerBuilder fakeBuilder(FakePreviewPlayer player) {
  return (target, {Map<String, String> headers = const {}}) => player;
}

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(body: child),
    );
  }

  Future<void> flush(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  tearDown(() async {});

  testWidgets('VideoPlayerPage 展示标题并在打开后自动播放', (tester) async {
    final fake = FakePreviewPlayer();
    await tester.pumpWidget(
      wrap(
        VideoPlayerPage(
          source: '/data/video.mp4',
          title: '测试视频_01',
          previewBuilder: fakeBuilder(fake),
        ),
      ),
    );
    await flush(tester);

    expect(find.text('测试视频_01'), findsOneWidget);
    expect(fake.initializeCount, 1);

    // 进入播放器即播放，无需用户再点一次
    expect(fake.calls, contains('play'));
    expect(fake.state.value.isPlaying, isTrue);
    expect(find.byTooltip('暂停'), findsOneWidget);

    // 播放态切换为暂停
    await tester.tap(find.byTooltip('暂停'));
    await tester.pump();
    expect(fake.calls, contains('pause'));
    expect(fake.state.value.isPlaying, isFalse);

    // 再点播放恢复
    await tester.tap(find.byTooltip('播放'));
    await tester.pump();
    expect(fake.state.value.isPlaying, isTrue);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('VideoPlayerPage 3 秒无操作自动隐藏控制层，点击恢复', (tester) async {
    final fake = FakePreviewPlayer();
    await tester.pumpWidget(
      wrap(
        VideoPlayerPage(
          source: '/data/video.mp4',
          title: '自动隐藏',
          previewBuilder: fakeBuilder(fake),
        ),
      ),
    );
    await flush(tester);

    AnimatedOpacity overlay() => tester.widget<AnimatedOpacity>(
          find.byKey(const Key('playerControlsOverlay')),
        );
    expect(overlay().opacity, 1);

    // 3 秒后自动隐藏
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 300));
    expect(overlay().opacity, 0);

    // 点击画面恢复显示
    await tester.tap(find.byKey(const Key('playerTapArea')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(overlay().opacity, 1);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('VideoPlayerPage 拖动进度条触发 seekTo', (tester) async {
    final fake = FakePreviewPlayer();
    // 预置 position 便于判定变化
    await tester.pumpWidget(
      wrap(
        VideoPlayerPage(
          source: '/data/video.mp4',
          title: 'Seek',
          previewBuilder: fakeBuilder(fake),
        ),
      ),
    );
    await flush(tester);

    final slider = find.byType(Slider);
    expect(slider, findsOneWidget);
    await tester.drag(slider, const Offset(120, 0));
    await tester.pump();

    expect(fake.seeks, isNotEmpty);
    expect(fake.seeks.last, greaterThan(Duration.zero));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('VideoPlayerPage 倍速选择调用 setPlaybackSpeed', (tester) async {
    final fake = FakePreviewPlayer();
    await tester.pumpWidget(
      wrap(
        VideoPlayerPage(
          source: '/data/video.mp4',
          title: 'Speed',
          previewBuilder: fakeBuilder(fake),
        ),
      ),
    );
    await flush(tester);

    await tester.tap(find.byTooltip('倍速'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.5x'));
    await tester.pump();

    expect(fake.speeds, contains(1.5));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('VideoPlayerPage 右侧外部打开/分享入口存在并回调', (tester) async {
    final fake = FakePreviewPlayer();
    var opened = 0;
    var shared = 0;
    await tester.pumpWidget(
      wrap(
        VideoPlayerPage(
          source: '/data/video.mp4',
          title: '外部打开',
          previewBuilder: fakeBuilder(fake),
          onOpenExternal: () async => opened++,
          onShareFile: () async => shared++,
        ),
      ),
    );
    await flush(tester);

    expect(find.byTooltip('外部打开'), findsOneWidget);
    expect(find.byTooltip('分享'), findsOneWidget);
    expect(find.byTooltip('返回'), findsOneWidget);

    await tester.tap(find.byTooltip('外部打开'));
    await tester.pump();
    await tester.tap(find.byTooltip('分享'));
    await tester.pump();
    expect(opened, 1);
    expect(shared, 1);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('InlineVideoPreview 初始化与静音/播放切换', (tester) async {
    final fake = FakePreviewPlayer();
    await tester.pumpWidget(
      wrap(
        InlineVideoPreview(
          url: 'https://cdn.example.org/master.m3u8',
          headers: const {'Referer': 'https://example.org/'},
          builder: fakeBuilder(fake),
        ),
      ),
    );
    await flush(tester);

    expect(fake.initializeCount, 1);
    expect(fake.calls, isNot(contains('play'))); // autoplay 默认关闭

    // 播放
    await tester.tap(find.byTooltip('播放').first);
    await tester.pump();
    expect(fake.state.value.isPlaying, isTrue);

    // 静音
    await tester.tap(find.byTooltip('静音'));
    await tester.pump();
    expect(fake.volumes, contains(0.0));
    expect(fake.state.value.volume, 0.0);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('InlineVideoPreview autoplay 自动播放', (tester) async {
    final fake = FakePreviewPlayer();
    await tester.pumpWidget(
      wrap(
        InlineVideoPreview(
          url: 'https://cdn.example.org/master.m3u8',
          autoplay: true,
          builder: fakeBuilder(fake),
        ),
      ),
    );
    await flush(tester);

    expect(fake.calls, contains('play'));
    expect(fake.state.value.isPlaying, isTrue);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('InlineVideoPreview 加载失败展示重试并可恢复', (tester) async {
    final fake1 = FakePreviewPlayer()..initializeError = '网络错误';
    final fake2 = FakePreviewPlayer();
    var count = 0;
    PreviewPlayer factory(PlayerTarget target,
        {Map<String, String> headers = const {}}) {
      count++;
      return count == 1 ? fake1 : fake2;
    }

    await tester.pumpWidget(
      wrap(
        InlineVideoPreview(url: 'https://cdn.example.org/x.m3u8', builder: factory),
      ),
    );
    await flush(tester);

    expect(find.textContaining('试播失败'), findsOneWidget);

    // 重试：使用第二个（健康）播放器
    await tester.tap(find.text('重试'));
    await flush(tester);
    expect(fake2.initializeCount, 1);
    expect(find.textContaining('试播失败'), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });
}