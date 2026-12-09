import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/browser_navigation_gate.dart';
import 'package:litedl/features/browser/browser_web_settings.dart';
import 'package:litedl/features/browser/cross_domain_guard.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/features/browser/sniff_drawer.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/player/inline_video_preview.dart';
import 'package:litedl/features/player/player_seek_gesture.dart';
import 'package:litedl/features/player/preview_player.dart';
import 'package:litedl/features/player/video_player_page.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

class _StubPlayer implements PreviewPlayer {
  _StubPlayer({
    PreviewPlayerValue initial = const PreviewPlayerValue(),
    this.aspectRatio = 16 / 9,
  }) : _state = ValueNotifier(initial);

  final ValueNotifier<PreviewPlayerValue> _state;
  final double aspectRatio;
  final List<Duration> seeks = [];

  @override
  ValueListenable<PreviewPlayerValue> get state => _state;

  @override
  Future<void> initialize() async {
    _state.value = _state.value.copyWith(
      initialized: true,
      duration: const Duration(minutes: 2),
      playbackSpeed: 1.0,
      volume: 1.0,
      aspectRatio: aspectRatio,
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
  Widget buildView({BoxFit fit = BoxFit.contain, double? aspectRatioOverride}) =>
      const ColoredBox(color: Color(0xFF000000));

  @override
  Future<void> dispose() async => _state.dispose();
}

void main() {
  test('buildBrowserSettings enables shouldOverrideUrlLoading, blocks JS popups, and enables pinch zoom', () {
    final settings = buildBrowserSettings(isDark: false);
    expect(settings.useShouldOverrideUrlLoading, isTrue);
    expect(settings.javaScriptCanOpenWindowsAutomatically, isFalse);
    expect(settings.supportMultipleWindows, isTrue);
    expect(settings.supportZoom, isTrue);
    expect(settings.builtInZoomControls, isTrue);
    expect(settings.displayZoomControls, isFalse);
    expect(settings.useWideViewPort, isTrue);
    expect(settings.loadWithOverviewMode, isFalse);
    expect(settings.preferredContentMode, UserPreferredContentMode.MOBILE);

    applyBrowserViewportMode(settings, desktop: true);
    expect(settings.supportZoom, isTrue);
    expect(settings.builtInZoomControls, isTrue);
    expect(settings.displayZoomControls, isFalse);
    expect(settings.useWideViewPort, isTrue);
    expect(settings.loadWithOverviewMode, isTrue);
    expect(settings.preferredContentMode, UserPreferredContentMode.DESKTOP);

    applyBrowserViewportMode(settings, desktop: false);
    expect(settings.loadWithOverviewMode, isFalse);
    expect(settings.preferredContentMode, UserPreferredContentMode.MOBILE);
  });

  testWidgets('BrowserNavigationGate allows iframe subframes but blocks main-frame cross-site on cancel',
      (tester) async {
    late BrowserNavigationGate gate;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Builder(
          builder: (context) {
            gate = BrowserNavigationGate(
              guard: CrossDomainGuard(enabled: true)..enter('https://example.com/watch'),
              confirmEnabled: () => true,
              context: () => context,
              onLog: (_) {},
            );
            return const Scaffold(body: SizedBox.expand());
          },
        ),
      ),
    );

    final subFrameHttps = await gate.onNavigation(
      NavigationAction(
        request: URLRequest(url: WebUri('https://player.cdn.test/embed.html')),
        isForMainFrame: false,
        hasGesture: false,
        isRedirect: false,
      ),
    );
    expect(subFrameHttps, NavigationActionPolicy.ALLOW);
    expect(find.text('确认跳转'), findsNothing);

    final subFrameScheme = await gate.onNavigation(
      NavigationAction(
        request: URLRequest(url: WebUri('intent://open/#Intent')),
        isForMainFrame: false,
        hasGesture: false,
        isRedirect: false,
      ),
    );
    expect(subFrameScheme, NavigationActionPolicy.CANCEL);

    final mainFuture = gate.onNavigation(
      NavigationAction(
        request: URLRequest(url: WebUri('https://ads.third.test/go')),
        isForMainFrame: true,
        hasGesture: true,
        isRedirect: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('确认跳转'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await mainFuture, NavigationActionPolicy.CANCEL);

    final loadedUrls = <String>[];
    CreateWindowAction win(int id, String u) => CreateWindowAction(
          windowId: id,
          request: URLRequest(url: WebUri(u)),
          isForMainFrame: true,
        );
    expect(await gate.onCreateWindow(win(1, 'about:blank'), null, loadUrl: (u) async => loadedUrls.add(u)), isFalse);
    expect(await gate.onCreateWindow(win(2, 'intent://jump'), null, loadUrl: (u) async => loadedUrls.add(u)), isFalse);

    final crossPopFuture = gate.onCreateWindow(
      win(3, 'https://popup.third.test/ad'),
      null,
      loadUrl: (u) async => loadedUrls.add(u),
    );
    await tester.pumpAndSettle();
    expect(find.text('确认跳转'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await crossPopFuture, isFalse);
    expect(loadedUrls, isEmpty);
  });

  testWidgets('SniffDrawerPanel shows hint on empty whitelist and filters existing items once keyword added',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppSettingsStore.create();
    final gateway = FakeDownloadEngineGateway();
    final downloads = DownloadsController(gateway: gateway, settingsStore: store);
    await downloads.init();
    final sniff = SniffController(gateway: gateway, downloads: downloads);
    addTearDown(sniff.dispose);

    sniff.capture(url: 'https://cdn.a.com/movie/index.m3u8', pageTitle: '正片');
    sniff.capture(url: 'https://cdn.b.com/trailer/clip.mp4', pageTitle: '预告');

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: SniffDrawerPanel(sniff: sniff, downloads: downloads),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('嗅探结果 (2)'), findsOneWidget);

    await tester.tap(find.text('仅看白名单'));
    await tester.pumpAndSettle();
    expect(find.text('已开启白名单但暂无启用关键字，点右侧 + 添加后生效'), findsOneWidget);
    expect(find.text('嗅探结果 (2)'), findsOneWidget);

    await downloads.addFilterRule(isBlacklist: false, keyword: 'movie');
    await tester.pumpAndSettle();
    expect(find.text('已开启白名单但暂无启用关键字，点右侧 + 添加后生效'), findsNothing);
    expect(find.text('嗅探结果 (1)'), findsOneWidget);
    expect(find.text('已过滤 1 条'), findsOneWidget);
  });

  test('computeSwipeSeekTarget computes proportional seek and clamps bounds', () {
    const duration = Duration(seconds: 60);
    expect(
      computeSwipeSeekTarget(
        startPosition: const Duration(seconds: 20),
        duration: duration,
        dragDx: 100,
        width: 400,
      ),
      const Duration(seconds: 35),
    );
    expect(
      computeSwipeSeekTarget(
        startPosition: const Duration(seconds: 5),
        duration: duration,
        dragDx: -200,
        width: 400,
      ),
      Duration.zero,
    );
  });

  testWidgets('VideoPlayerPage supports horizontal swipe seek and network initialPosition',
      (tester) async {
    final capturedTargets = <PlayerTarget>[];
    final capturedHeaders = <Map<String, String>>[];
    final stub = _StubPlayer();

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: VideoPlayerPage(
          source: 'https://cdn.test/video.m3u8',
          title: '全屏试播',
          headers: const {'Referer': 'https://site.test/'},
          isNetwork: true,
          initialPosition: const Duration(seconds: 30),
          previewBuilder: (target, {Map<String, String> headers = const {}}) {
            capturedTargets.add(target);
            capturedHeaders.add(headers);
            return stub;
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(capturedTargets.single, isA<NetworkTarget>());
    expect(capturedHeaders.single['Referer'], 'https://site.test/');
    expect(stub.seeks.first, const Duration(seconds: 30));

    final gesture = await tester.startGesture(const Offset(400, 300));
    await gesture.moveBy(const Offset(30, 0));
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(find.byKey(const Key('swipeSeekHud')), findsOneWidget);

    await gesture.up();
    await tester.pump();
    expect(find.byKey(const Key('swipeSeekHud')), findsNothing);
    expect(stub.seeks.length, 2);
    expect(stub.seeks.last, greaterThan(const Duration(seconds: 30)));
  });

  testWidgets('InlineVideoPreview supports horizontal swipe seek and fullscreen launch',
      (tester) async {
    final created = <_StubPlayer>[];
    final targets = <PlayerTarget>[];
    final capturedHeaders = <Map<String, String>>[];

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: InlineVideoPreview(
            url: 'https://cdn.test/stream.m3u8',
            title: '片花预览',
            headers: const {'Referer': 'https://page.test/'},
            builder: (target, {Map<String, String> headers = const {}}) {
              targets.add(target);
              capturedHeaders.add(headers);
              final p = _StubPlayer();
              created.add(p);
              return p;
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final area = find.byKey(const Key('previewSwipeSeekArea'));
    final center = tester.getCenter(area);
    final gesture = await tester.startGesture(center);
    await gesture.moveBy(const Offset(30, 0));
    await gesture.moveBy(const Offset(80, 0));
    await tester.pump();
    expect(find.byKey(const Key('swipeSeekHud')), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(created.first.seeks.single, greaterThan(Duration.zero));

    await tester.tap(find.byTooltip('全屏播放'));
    await tester.pumpAndSettle();

    expect(find.byType(VideoPlayerPage), findsOneWidget);
    expect(find.text('片花预览'), findsOneWidget);
    expect(targets.length, 2);
    expect(targets.last, isA<NetworkTarget>());
    expect(capturedHeaders.last['Referer'], 'https://page.test/');
  });

  testWidgets('VideoPlayerPage orientation button toggles fullscreen and fullscreenExit icons',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: VideoPlayerPage(
          source: '/data/local.mp4',
          previewBuilder: (_, {Map<String, String> headers = const {}}) =>
              _StubPlayer(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    AppIcon iconFor(String tooltip) => tester.widget<AppIcon>(
          find.descendant(
            of: find.byTooltip(tooltip),
            matching: find.byType(AppIcon),
          ),
        );

    expect(iconFor('横屏').kind, AppIconKind.fullscreen);
    await tester.tap(find.byTooltip('横屏'));
    await tester.pump();
    expect(iconFor('竖屏').kind, AppIconKind.fullscreenExit);

    await tester.tap(find.byTooltip('竖屏'));
    await tester.pump();
    expect(iconFor('横屏').kind, AppIconKind.fullscreen);
  });

  testWidgets('VideoPlayerPage autoLandscape rotates only for landscape videos',
      (tester) async {
    AppIcon iconFor(String tooltip) => tester.widget<AppIcon>(
          find.descendant(
            of: find.byTooltip(tooltip),
            matching: find.byType(AppIcon),
          ),
        );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: VideoPlayerPage(
          source: 'https://cdn.test/wide.m3u8',
          autoLandscape: true,
          previewBuilder: (_, {Map<String, String> headers = const {}}) =>
              _StubPlayer(aspectRatio: 16 / 9),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(iconFor('竖屏').kind, AppIconKind.fullscreenExit);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: VideoPlayerPage(
          key: const ValueKey('portrait_video'),
          source: 'https://cdn.test/tall.m3u8',
          autoLandscape: true,
          previewBuilder: (_, {Map<String, String> headers = const {}}) =>
              _StubPlayer(aspectRatio: 9 / 16),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(iconFor('横屏').kind, AppIconKind.fullscreen);
  });
}
