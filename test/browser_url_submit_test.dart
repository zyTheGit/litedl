import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/browser/browser_constants.dart';
import 'package:litedl/features/browser/browser_empty_state.dart';
import 'package:litedl/features/browser/browser_page.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

class _FakeWebPlatform extends InAppWebViewPlatform {
  _FakeWebWidget? lastWidget;
  _FakeWebController? lastController;
  Completer<void>? userScriptGate;

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) {
    final w = _FakeWebWidget(params, this);
    lastWidget = w;
    return w;
  }

  @override
  PlatformPullToRefreshController createPlatformPullToRefreshController(
    PlatformPullToRefreshControllerCreationParams params,
  ) =>
      _FakePullToRefresh(params);
}

class _FakePullToRefresh extends PlatformPullToRefreshController {
  _FakePullToRefresh(super.params) : super.implementation();

  @override
  Future<void> setColor(Color color) async {}

  @override
  Future<void> setBackgroundColor(Color color) async {}

  @override
  Future<void> endRefreshing() async {}

  @override
  void dispose({bool isKeepAlive = false}) {}
}

class _FakeWebWidget extends PlatformInAppWebViewWidget {
  _FakeWebWidget(super.params, this.platform) : super.implementation();

  final _FakeWebPlatform platform;
  _FakeWebController? _controller;

  InAppWebViewController get wrappedController =>
      params.controllerFromPlatform?.call(_controller!) as InAppWebViewController;

  void triggerCreated() {
    _controller = _FakeWebController(
      PlatformInAppWebViewControllerCreationParams(id: 1, webviewParams: params),
      platform,
    );
    platform.lastController = _controller;
    params.onWebViewCreated?.call(wrappedController);
  }

  Future<void> emitLoadStart(WebUri? url) async {
    final cb = params.onLoadStart;
    if (cb != null) await Future.sync(() => cb(wrappedController, url));
  }

  Future<void> emitLoadStop(WebUri? url) async {
    final cb = params.onLoadStop;
    if (cb != null) await Future.sync(() => cb(wrappedController, url));
  }

  void emitVisitedHistory(WebUri? url, bool? isReload) {
    params.onUpdateVisitedHistory?.call(wrappedController, url, isReload);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand(key: Key('fakeWebView'));

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      throw UnimplementedError();

  @override
  void dispose() {}
}

class _FakeWebController extends PlatformInAppWebViewController {
  _FakeWebController(super.params, this.platform) : super.implementation();

  final _FakeWebPlatform platform;
  final List<String> events = [];
  final List<String> loadedUrls = [];

  @override
  void addJavaScriptHandler({
    required String handlerName,
    required JavaScriptHandlerCallback callback,
  }) {
    events.add('addJavaScriptHandler:$handlerName');
  }

  @override
  Future<void> addUserScript({required UserScript userScript}) async {
    events.add('addUserScript');
    final gate = platform.userScriptGate;
    if (gate != null && !gate.isCompleted) await gate.future;
  }

  @override
  Future<void> loadUrl({
    required URLRequest urlRequest,
    Uri? iosAllowingReadAccessTo,
    WebUri? allowingReadAccessTo,
  }) async {
    final url = urlRequest.url?.toString() ?? '';
    events.add('loadUrl:$url');
    loadedUrls.add(url);
  }

  @override
  Future<bool> canGoBack() async => false;

  @override
  Future<bool> canGoForward() async => false;

  @override
  Future<String?> getTitle() async => '测试页面';

  @override
  Future<void> pause() async {}

  @override
  Future<void> pauseTimers() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> resumeTimers() async {}

  @override
  Future<dynamic> evaluateJavascript({
    required String source,
    ContentWorld? contentWorld,
  }) async =>
      null;

  @override
  void dispose({bool isKeepAlive = false}) {}
}

Future<DownloadsController> _makeDownloadsController() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppSettingsStore.create();
  final controller = DownloadsController(
    gateway: FakeDownloadEngineGateway(),
    settingsStore: store,
  );
  await controller.init();
  return controller;
}

String _addressText(WidgetTester tester) {
  final field = tester.widget<TextField>(find.byType(TextField));
  return field.controller!.text;
}

void main() {
  group('shouldIgnoreBlankNavigation', () {
    test('ignores blank callbacks while pendingUrl is set', () {
      for (final blank in [kBrowserBlankUrl, '', null]) {
        expect(
          shouldIgnoreBlankNavigation(
            url: blank,
            pendingUrl: 'https://example.com/video',
            currentUrl: 'https://example.com/video',
            loading: true,
          ),
          isTrue,
        );
      }
    });

    test('ignores blank callbacks while actively loading a real URL', () {
      for (final blank in [kBrowserBlankUrl, '', null]) {
        expect(
          shouldIgnoreBlankNavigation(
            url: blank,
            pendingUrl: null,
            currentUrl: 'https://example.com/video',
            loading: true,
          ),
          isTrue,
        );
      }
    });

    test('does not ignore blank when idle or target is real URL', () {
      expect(
        shouldIgnoreBlankNavigation(
          url: kBrowserBlankUrl,
          pendingUrl: null,
          currentUrl: 'https://example.com/video',
          loading: false,
        ),
        isFalse,
      );
      expect(
        shouldIgnoreBlankNavigation(
          url: 'https://example.com/next',
          pendingUrl: 'https://example.com/video',
          currentUrl: 'https://example.com/video',
          loading: true,
        ),
        isFalse,
      );
    });
  });

  group('BrowserPage URL submit', () {
    late _FakeWebPlatform fakePlatform;

    setUpAll(() {
      fakePlatform = _FakeWebPlatform();
      InAppWebViewPlatform.instance = fakePlatform;
    });

    setUp(() {
      fakePlatform.lastWidget = null;
      fakePlatform.lastController = null;
      fakePlatform.userScriptGate = null;
    });

    testWidgets('initial submit does not mount about:blank or clear address bar', (tester) async {
      final downloads = await _makeDownloadsController();
      addTearDown(downloads.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(body: BrowserPage(controller: downloads)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'example.com/video');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pump();

      final webWidget = fakePlatform.lastWidget!;
      expect(webWidget.params.initialUrlRequest, isNull);
      expect(_addressText(tester), 'https://example.com/video');
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      // Simulate attach() awaiting userScriptGate while transient blank callbacks arrive.
      final gate = Completer<void>();
      fakePlatform.userScriptGate = gate;
      webWidget.triggerCreated();
      await tester.pump();

      webWidget.emitVisitedHistory(WebUri(kBrowserBlankUrl), false);
      await webWidget.emitLoadStart(WebUri(kBrowserBlankUrl));
      await webWidget.emitLoadStop(WebUri(kBrowserBlankUrl));
      await tester.pump();

      expect(_addressText(tester), 'https://example.com/video');
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      // Finish attach(); user scripts must be attached before loadUrl runs.
      gate.complete();
      await tester.pump();
      await tester.pump();
      final webCtrl = fakePlatform.lastController!;
      expect(webCtrl.loadedUrls, ['https://example.com/video']);
      final firstLoadIdx = webCtrl.events.indexOf('loadUrl:https://example.com/video');
      expect(webCtrl.events.indexOf('addUserScript'), lessThan(firstLoadIdx));

      // Transient blank callbacks arriving after loadUrl (_pendingUrl == null, _loading == true)
      // must also be ignored so the address bar never clears.
      webWidget.emitVisitedHistory(WebUri(kBrowserBlankUrl), false);
      await webWidget.emitLoadStart(WebUri(kBrowserBlankUrl));
      await webWidget.emitLoadStop(WebUri(kBrowserBlankUrl));
      await tester.pump();

      expect(_addressText(tester), 'https://example.com/video');
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      await webWidget.emitLoadStart(WebUri('https://example.com/video'));
      await tester.pump();
      expect(_addressText(tester), 'https://example.com/video');

      await webWidget.emitLoadStop(WebUri('https://example.com/video'));
      await tester.pump();
      expect(_addressText(tester), 'https://example.com/video');
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('subsequent submit ignores transient blank callbacks', (tester) async {
      final downloads = await _makeDownloadsController();
      addTearDown(downloads.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(body: BrowserPage(controller: downloads)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'https://first.test/a');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pump();

      final webWidget = fakePlatform.lastWidget!;
      webWidget.triggerCreated();
      await tester.pump();
      await tester.pump();
      await webWidget.emitLoadStart(WebUri('https://first.test/a'));
      await webWidget.emitLoadStop(WebUri('https://first.test/a'));
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'https://other.test/watch');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pump();

      expect(_addressText(tester), 'https://other.test/watch');
      webWidget.emitVisitedHistory(WebUri(kBrowserBlankUrl), false);
      await webWidget.emitLoadStart(null);
      await tester.pump();

      expect(_addressText(tester), 'https://other.test/watch');
      expect(fakePlatform.lastController!.loadedUrls.last, 'https://other.test/watch');
    });

    testWidgets('closing page while onWebViewCreated awaits attach skips stale loadUrl',
        (tester) async {
      final downloads = await _makeDownloadsController();
      addTearDown(downloads.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(body: BrowserPage(controller: downloads)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'example.com/video');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pump();

      final gate = Completer<void>();
      fakePlatform.userScriptGate = gate;
      fakePlatform.lastWidget!.triggerCreated();
      await tester.pump();

      await tester.tap(find.byKey(const Key('browserTabsBtn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('browserTabClose_tab_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('tabsSheetCloseBtn')));
      await tester.pumpAndSettle();
      expect(find.byType(BrowserEmptyState), findsOneWidget);
      expect(_addressText(tester), '');

      gate.complete();
      await tester.pumpAndSettle();

      expect(fakePlatform.lastController!.loadedUrls, isEmpty);
      expect(find.byType(BrowserEmptyState), findsOneWidget);
      expect(_addressText(tester), '');
    });
  });
}
