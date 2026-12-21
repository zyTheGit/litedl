import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/features/player/quality_selector.dart';
import 'package:litedl/features/player/video_player_page.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlayer implements PreviewPlayer {
  final ValueNotifier<PreviewPlayerValue> _state =
      ValueNotifier(const PreviewPlayerValue());
  final List<Duration> seeks = [];
  final List<String> calls = [];

  @override
  ValueListenable<PreviewPlayerValue> get state => _state;

  Future<void> setBuffering(bool buffering) async {
    _state.value = _state.value.copyWith(isBuffering: buffering);
  }

  @override
  Future<void> initialize() async {
    _state.value = _state.value.copyWith(
      initialized: true,
      duration: const Duration(minutes: 10),
      playbackSpeed: 1.0,
      volume: 1.0,
    );
  }

  @override
  Future<void> play() async {
    calls.add('play');
    _state.value = _state.value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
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
  void removeListener(VoidCallback listener) =>
      _state.removeListener(listener);

  @override
  Widget buildView({BoxFit fit = BoxFit.contain, double? aspectRatioOverride}) =>
      const ColoredBox(color: Color(0xFF000000));

  @override
  Future<void> dispose() async {
    calls.add('dispose');
  }
}

class _Factory {
  final List<_FakePlayer> created = [];
  final List<PlayerTarget> targets = [];

  PreviewPlayer call(PlayerTarget target, {Map<String, String> headers = const {}}) {
    targets.add(target);
    final player = _FakePlayer();
    created.add(player);
    return player;
  }
}

VideoVariant _variant(String label, String url, int height) {
  return VideoVariant(
    url: url,
    qualityLabel: label,
    codecLabel: 'H.264',
    height: height,
    bandwidth: height * 3000,
  );
}

void main() {
  setUp(PlayerQualityPinStore.clear);
  tearDown(PlayerQualityPinStore.clear);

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

  Future<void> settleSwap(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
  }

  testWidgets('多码率源展示画质入口，手动切换后恢复进度并继续播放', (tester) async {
    final factory = _Factory();
    await tester.pumpWidget(
      wrap(
        VideoPlayerPage(
          source: 'https://cdn.example.org/master.m3u8',
          isNetwork: true,
          title: '画质切换',
          variants: [
            _variant('1080P', 'https://cdn.example.org/1080.m3u8', 1080),
            _variant('720P', 'https://cdn.example.org/720.m3u8', 720),
          ],
          previewBuilder: factory.call,
        ),
      ),
    );
    await flush(tester);
    await settleSwap(tester);

    // 自动档也必须真正切到最高码流，不能"显示 1080P、播放原始低码率源"。
    expect((factory.targets.last as NetworkTarget).url,
        'https://cdn.example.org/1080.m3u8');
    expect(find.text('画质 1080P'), findsOneWidget);

    final first = factory.created.last;
    await first.seekTo(const Duration(seconds: 42));
    await tester.pump();

    await tester.tap(find.text('画质 1080P'));
    await tester.pumpAndSettle();
    expect(find.text('自动适应网络'), findsWidgets);

    await tester.tap(find.text('720P'));
    await tester.pumpAndSettle();

    final target = factory.targets.last as NetworkTarget;
    expect(target.url, 'https://cdn.example.org/720.m3u8');
    final second = factory.created.last;
    expect(second.seeks, contains(const Duration(seconds: 42)));
    expect(second.calls, contains('play'));
    expect(find.text('画质 720P'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('连续缓冲自动降一档并展示提示浮层', (tester) async {
    final factory = _Factory();
    var fakeNow = const Duration(seconds: 100);
    await tester.pumpWidget(
      wrap(
        VideoPlayerPage(
          source: 'https://cdn.example.org/master.m3u8',
          isNetwork: true,
          variants: [
            _variant('1080P', 'https://cdn.example.org/1080.m3u8', 1080),
            _variant('720P', 'https://cdn.example.org/720.m3u8', 720),
          ],
          previewBuilder: factory.call,
          seekGracePeriod: Duration.zero,
          now: () => fakeNow,
        ),
      ),
    );
    await flush(tester);
    await settleSwap(tester);

    final first = factory.created.last;
    for (var i = 0; i < 3; i++) {
      fakeNow += const Duration(seconds: 3);
      await first.setBuffering(true);
      await tester.pump();
      fakeNow += const Duration(seconds: 2);
      await first.setBuffering(false);
      await tester.pump();
    }
    await settleSwap(tester);

    final target = factory.targets.last as NetworkTarget;
    expect(target.url, 'https://cdn.example.org/720.m3u8');
    expect(find.byKey(const Key('qualityHint')), findsOneWidget);
    expect(find.text('网络较慢，已自动切换至 720P'), findsOneWidget);
    expect(find.text('画质 720P'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('手动钉住当前画质后不再自动降级，且重进同一视频保持固定画质', (tester) async {
    final factory = _Factory();
    var fakeNow = const Duration(seconds: 100);
    Widget buildPage() => wrap(
          VideoPlayerPage(
            source: 'https://cdn.example.org/master.m3u8',
            isNetwork: true,
            variants: [
              _variant('1080P', 'https://cdn.example.org/1080.m3u8', 1080),
              _variant('720P', 'https://cdn.example.org/720.m3u8', 720),
            ],
            previewBuilder: factory.call,
            seekGracePeriod: Duration.zero,
            now: () => fakeNow,
          ),
        );

    await tester.pumpWidget(buildPage());
    await flush(tester);

    await tester.tap(find.text('画质 1080P'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('720P'));
    await tester.pumpAndSettle();
    final swapsAfterPin = factory.targets.length;

    final pinned = factory.created.last;
    for (var i = 0; i < 3; i++) {
      fakeNow += const Duration(seconds: 3);
      await pinned.setBuffering(true);
      await tester.pump();
      fakeNow += const Duration(seconds: 2);
      await pinned.setBuffering(false);
      await tester.pump();
    }
    await settleSwap(tester);

    expect(factory.targets.length, swapsAfterPin);
    expect(find.text('网络较慢，已自动切换至 720P'), findsNothing);
    expect(find.text('画质 720P'), findsOneWidget);

    // 退出后重新打开同一视频，仍保留 720P 手动固定状态。
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(buildPage());
    await flush(tester);
    await settleSwap(tester);

    expect((factory.targets.last as NetworkTarget).url, 'https://cdn.example.org/720.m3u8');
    expect(find.text('画质 720P'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('手动锁档落盘，模拟冷启动回填后仍保持锁档', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await PlayerQualityPinStore.attach(prefs);
    final factory = _Factory();
    Widget buildPage() => wrap(
          VideoPlayerPage(
            source: 'https://cdn.example.org/master.m3u8',
            isNetwork: true,
            variants: [
              _variant('1080P', 'https://cdn.example.org/1080.m3u8', 1080),
              _variant('720P', 'https://cdn.example.org/720.m3u8', 720),
            ],
            previewBuilder: factory.call,
          ),
        );

    await tester.pumpWidget(buildPage());
    await flush(tester);
    await settleSwap(tester);
    await tester.tap(find.text('画质 1080P'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('720P'));
    await tester.pumpAndSettle();
    expect((factory.targets.last as NetworkTarget).url,
        'https://cdn.example.org/720.m3u8');

    // 模拟进程被杀后冷启动：内存清空，从 SharedPreferences 回填。
    PlayerQualityPinStore.clear();
    await PlayerQualityPinStore.attach(prefs);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(buildPage());
    await flush(tester);
    await settleSwap(tester);

    expect((factory.targets.last as NetworkTarget).url,
        'https://cdn.example.org/720.m3u8');
    expect(find.text('画质 720P'), findsOneWidget);
    await tester.tap(find.text('画质 720P'));
    await tester.pumpAndSettle();
    expect(find.text('已固定当前画质'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('横屏小高度下画质弹层可滚动且不溢出', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final factory = _Factory();
    await tester.pumpWidget(
      wrap(
        VideoPlayerPage(
          source: 'https://cdn.example.org/master.m3u8',
          isNetwork: true,
          variants: [
            _variant('1080P', 'https://cdn.example.org/1080.m3u8', 1080),
            _variant('720P', 'https://cdn.example.org/720.m3u8', 720),
            _variant('480P', 'https://cdn.example.org/480.m3u8', 480),
            _variant('380P', 'https://cdn.example.org/380.m3u8', 380),
            _variant('240P', 'https://cdn.example.org/240.m3u8', 240),
          ],
          previewBuilder: factory.call,
        ),
      ),
    );
    await flush(tester);

    await tester.tap(find.text('画质 1080P'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('自动适应网络'), findsWidgets);
    expect(find.text('240P'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('单码率或本地播放不展示画质入口', (tester) async {
    final factory = _Factory();
    await tester.pumpWidget(
      wrap(
        VideoPlayerPage(
          source: 'https://cdn.example.org/single.m3u8',
          isNetwork: true,
          variants: [
            _variant('1080P', 'https://cdn.example.org/single.m3u8', 1080),
          ],
          previewBuilder: factory.call,
        ),
      ),
    );
    await flush(tester);
    expect(find.textContaining('画质 '), findsNothing);

    await tester.pumpWidget(const SizedBox());

    final localFactory = _Factory();
    await tester.pumpWidget(
      wrap(
        VideoPlayerPage(
          source: '/data/video.mp4',
          previewBuilder: localFactory.call,
        ),
      ),
    );
    await flush(tester);
    expect(find.textContaining('画质 '), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });
}
