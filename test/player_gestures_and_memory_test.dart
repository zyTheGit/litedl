import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/player/playback_position_store.dart';
import 'package:litedl/features/player/player_device_controls.dart';
import 'package:litedl/features/player/player_display_mode.dart';
import 'package:litedl/features/player/player_playback_controller.dart';
import 'package:litedl/features/player/player_seek_gesture.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlayer implements PreviewPlayer {
  _FakePlayer(this._state);
  final ValueNotifier<PreviewPlayerValue> _state;

  @override
  ValueListenable<PreviewPlayerValue> get state => _state;

  @override
  Widget buildView({BoxFit fit = BoxFit.contain, double? aspectRatioOverride}) =>
      const SizedBox.shrink();

  @override
  Future<void> initialize() async {
    _state.value = _state.value.copyWith(
      initialized: true,
      duration: const Duration(minutes: 10),
      isPlaying: true,
    );
  }

  @override
  Future<void> play() async =>
      _state.value = _state.value.copyWith(isPlaying: true);

  @override
  Future<void> pause() async =>
      _state.value = _state.value.copyWith(isPlaying: false);

  @override
  Future<void> seekTo(Duration position) async =>
      _state.value = _state.value.copyWith(position: position);

  @override
  Future<void> setPlaybackSpeed(double speed) async =>
      _state.value = _state.value.copyWith(playbackSpeed: speed);

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> dispose() async {}

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('PlaybackPositionStore 记忆大于 5 秒进度并忽略开头/结尾', () async {
    final store = await PlaybackPositionStore.create();
    const key = '/storage/emulated/0/Download/demo.mp4';
    const total = Duration(minutes: 10);

    await store.save(key, const Duration(seconds: 3), total);
    expect(store.load(key), isNull);

    await store.save(key, const Duration(minutes: 3, seconds: 20), total);
    expect(store.load(key), const Duration(minutes: 3, seconds: 20));

    await store.save(key, const Duration(minutes: 9, seconds: 57), total);
    expect(store.load(key), isNull);
  });

  test('PlayerPlaybackController 支持双击快进退/播放暂停与长按 2.0x 倍速恢复', () async {
    final notifier = ValueNotifier(const PreviewPlayerValue());
    final ctrl = PlayerPlaybackController(
      builder: (_, {headers = const {}}) => _FakePlayer(notifier),
      target: const LocalTarget('/tmp/a.mp4'),
      headers: const {},
      device: PlayerDeviceControls(),
    );
    addTearDown(ctrl.dispose);

    await ctrl.start(position: const Duration(seconds: 30));
    expect(notifier.value.position, const Duration(seconds: 30));

    await ctrl.handleDoubleTapZone(1);
    expect(notifier.value.position, const Duration(seconds: 40));

    await ctrl.handleDoubleTapZone(-1);
    expect(notifier.value.position, const Duration(seconds: 30));

    await ctrl.handleDoubleTapZone(0);
    expect(notifier.value.isPlaying, isFalse);

    await ctrl.setSpeed(1.25);
    await ctrl.setLongPressBoost(true);
    expect(notifier.value.playbackSpeed, 2.0);
    expect(ctrl.qualityHint, '2.0x 倍速播放中');

    await ctrl.setLongPressBoost(false);
    expect(notifier.value.playbackSpeed, 1.25);
  });

  testWidgets('PlayerSwipeSeekLayer 支持左右中双击分派与长按倍速回调', (tester) async {
    final zones = <int>[];
    final boosts = <bool>[];
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 300,
          height: 200,
          child: PlayerSwipeSeekLayer(
            gestureKey: const Key('layer'),
            position: Duration.zero,
            duration: const Duration(minutes: 5),
            enabled: true,
            onDoubleTapZone: zones.add,
            onLongPressSpeed: boosts.add,
            onSeekCommit: (_) {},
            child: const SizedBox.expand(),
          ),
        ),
      ),
    ));

    final box = tester.getRect(find.byKey(const Key('layer')));
    final left = Offset(box.left + 30, box.center.dy);
    final right = Offset(box.right - 30, box.center.dy);

    await tester.tapAt(left);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(left);
    await tester.pumpAndSettle();

    await tester.tapAt(right);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(right);
    await tester.pumpAndSettle();

    expect(zones, [-1, 1]);

    final gesture = await tester.startGesture(box.center);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(boosts, [true, false]);
  });

  testWidgets('PlayerDisplayButton 切换画面比例且分享/外部打开图标正常渲染', (tester) async {
    PlayerDisplayMode selected = PlayerDisplayMode.contain;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: StatefulBuilder(
        builder: (context, setState) => Scaffold(
          backgroundColor: Colors.black,
          body: Row(
            children: [
              const AppIcon(AppIconKind.share, color: Colors.white),
              const AppIcon(AppIconKind.externalOpen, color: Colors.white),
              PlayerDisplayButton(
                mode: selected,
                onSelected: (m) => setState(() => selected = m),
              ),
            ],
          ),
        ),
      ),
    ));

    expect(find.text('原始'), findsOneWidget);
    await tester.tap(find.text('原始'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('16:9'));
    await tester.pumpAndSettle();
    expect(selected, PlayerDisplayMode.ratio16x9);
    expect(find.text('16:9'), findsOneWidget);
  });
}
