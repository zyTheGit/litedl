import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/player/player_status_views.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/features/player/video_player_page.dart';
import 'package:litedl/shared/theme/app_theme.dart';

class _FakePlayer implements PreviewPlayer {
  _FakePlayer() : _state = ValueNotifier(const PreviewPlayerValue());

  final ValueNotifier<PreviewPlayerValue> _state;
  final List<Duration> seeks = [];

  @override
  ValueListenable<PreviewPlayerValue> get state => _state;

  void emit(PreviewPlayerValue Function(PreviewPlayerValue) update) {
    _state.value = update(_state.value);
  }

  @override
  Future<void> initialize() async {
    _state.value = _state.value.copyWith(
      initialized: true,
      duration: const Duration(minutes: 2, seconds: 30),
      playbackSpeed: 1.0,
      volume: 1.0,
    );
  }

  @override
  Future<void> play() async {
    if (_state.value.initialized) {
      _state.value = _state.value.copyWith(isPlaying: true);
    }
  }

  @override
  Future<void> pause() async {
    if (_state.value.initialized) {
      _state.value = _state.value.copyWith(isPlaying: false);
    }
  }

  @override
  Future<void> seekTo(Duration position) async {
    seeks.add(position);
    _state.value = _state.value.copyWith(position: position);
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setPlaybackSpeed(double speed) async {}

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  @override
  Widget buildView({
    BoxFit fit = BoxFit.contain,
    double? aspectRatioOverride,
  }) =>
      const ColoredBox(color: Colors.black);

  @override
  Future<void> dispose() async => _state.dispose();
}

Widget _wrapPage(_FakePlayer player) {
  return MaterialApp(
    theme: buildAppTheme(Brightness.light),
    home: VideoPlayerPage(
      source: 'https://cdn.example.org/movie.mp4',
      title: '测试视频',
      isNetwork: true,
      autoLandscape: false,
      previewBuilder: (_, {headers = const {}}) => player,
    ),
  );
}

void main() {
  testWidgets('VideoPlayerPage 拖动进度条后左下角显示加载提示并在 1s 后恢复', (tester) async {
    final player = _FakePlayer();
    await tester.pumpWidget(_wrapPage(player));
    await tester.pump();
    await tester.pump();

    await tester.drag(find.byType(Slider), const Offset(80, 0));
    await tester.pump();

    expect(player.seeks, isNotEmpty);
    expect(find.byTooltip('加载中'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('加载中'), findsNothing);
    expect(find.byTooltip('暂停'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('VideoPlayerPage 缓冲时左下角底栏显示加载提示', (tester) async {
    final player = _FakePlayer();
    await tester.pumpWidget(_wrapPage(player));
    await tester.pump();
    await tester.pump();

    player.emit((v) => v.copyWith(isBuffering: true));
    await tester.pump();

    expect(find.byTooltip('加载中'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    player.emit((v) => v.copyWith(isBuffering: false));
    await tester.pump();
    expect(find.byTooltip('加载中'), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('VideoPlayerPage 控制栏隐藏时横向拖拽加载仍显示左下角 loading', (tester) async {
    final player = _FakePlayer();
    await tester.pumpWidget(_wrapPage(player));
    await tester.pump();
    await tester.pump();

    // 等待控制栏自动隐藏（3 秒）
    await tester.pump(const Duration(seconds: 4));
    expect(find.byType(PlayerBottomLeftLoading), findsNothing);

    // 在画面上横向滑动快进
    await tester.drag(
      find.byKey(const Key('playerTapArea')),
      const Offset(120, 0),
    );
    await tester.pump();

    expect(player.seeks, isNotEmpty);
    expect(find.byType(PlayerBottomLeftLoading), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(PlayerBottomLeftLoading),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );

    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PlayerBottomLeftLoading), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });
}
