import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/browser/browser_load_handlers.dart';
import 'package:litedl/features/browser/browser_navigation_gate.dart';
import 'package:litedl/features/browser/cross_domain_guard.dart';

/// 只放行/拒绝，不进入协议白名单与跨站确认（那是 [BrowserNavigationGate] 自身的测试范围）。
class _Gate extends BrowserNavigationGate {
  _Gate()
      : super(
          guard: CrossDomainGuard(enabled: false),
          confirmEnabled: () => false,
          context: () => throw StateError('测试中不应弹跨站确认'),
          onLog: (_) {},
        );

  final List<String> documents = [];
  bool allow = true;
  Future<bool> Function(String url)? overrideDecision;

  @override
  Future<bool> onDocumentStart(String url, InAppWebViewController web) async {
    documents.add(url);
    if (overrideDecision != null) {
      return overrideDecision!(url);
    }
    return allow;
  }
}

class _Controller extends PlatformInAppWebViewController {
  _Controller()
      : super.implementation(PlatformInAppWebViewControllerCreationParams(id: 1));

  int stopCalls = 0;
  final List<String> loaded = [];

  @override
  Future<void> stopLoading() async => stopCalls++;

  @override
  Future<bool> canGoBack() async => false;

  @override
  Future<void> loadUrl({
    required URLRequest urlRequest,
    Uri? iosAllowingReadAccessTo,
    WebUri? allowingReadAccessTo,
  }) async =>
      loaded.add(urlRequest.url?.toString() ?? '');

  @override
  Future<String?> getTitle() async => '页面标题';

  @override
  void dispose({bool isKeepAlive = false}) {}
}

/// 记录所有回调，便于断言副作用而不依赖真实 WebView。
class _Harness {
  _Harness({Duration stallTimeout = const Duration(seconds: 15)}) {
    load = BrowserLoadHandlers(
      navGate: gate,
      currentUrl: () => currentUrl,
      ignoreBlank: (_) => false,
      onMainFrameStart: (target) => mainFrameTarget = target,
      refreshHistory: (_) => refreshed++,
      stopLoading: () async => stops++,
      onRendererGone: () => recreated++,
      onMainFrameStarted: (target) => sessionTarget = target,
      onTitleResolved: (url, title) {
        titleUrl = url;
        titleText = title;
      },
      log: (message, [detail]) => logs.add(detail == null ? message : '$message $detail'),
      isMounted: () => true,
      stallTimeout: stallTimeout,
    );
  }

  final gate = _Gate();
  final controller = _Controller();
  final logs = <String>[];
  late final BrowserLoadHandlers load;
  String currentUrl = 'https://example.test/';
  String? mainFrameTarget;
  String? sessionTarget;
  String? titleUrl;
  String? titleText;
  int refreshed = 0;
  int stops = 0;
  int recreated = 0;

  InAppWebViewController get web =>
      InAppWebViewController.fromPlatform(platform: controller);
}

void main() {
  testWidgets('onLoadStart 点亮进度条，进度到 100 结束加载', (tester) async {
    final h = _Harness();
    addTearDown(h.load.dispose);

    await h.load.onLoadStart(h.web, WebUri('https://example.test/a'));
    expect(h.gate.documents, ['https://example.test/a']);
    expect(h.load.loading.value, isTrue);
    expect(h.mainFrameTarget, 'https://example.test/a');
    expect(h.sessionTarget, 'https://example.test/a');
    expect(h.logs.single, contains('开始加载'));

    h.load.onProgressChanged(40);
    expect(h.load.loading.value, isTrue);

    h.load.onProgressChanged(100);
    expect(h.load.loading.value, isFalse);
    expect(h.stops, 0);
  });

  testWidgets('导航被拦截时不点亮进度条也不更新地址栏', (tester) async {
    final h = _Harness()..gate.allow = false;
    addTearDown(h.load.dispose);

    await h.load.onLoadStart(h.web, WebUri('https://evil.test/'));
    expect(h.load.loading.value, isFalse);
    expect(h.mainFrameTarget, isNull);
    expect(h.sessionTarget, isNull);
  });

  testWidgets('进度停滞超过 15 秒自动停止并调用 stopLoading', (tester) async {
    final h = _Harness();
    addTearDown(h.load.dispose);

    h.load.markLoading(true);
    await tester.pump(const Duration(seconds: 14));
    expect(h.load.loading.value, isTrue);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(h.load.loading.value, isFalse);
    expect(h.stops, 1);
    expect(h.logs.last, contains('加载停滞超过 15 秒'));
  });

  testWidgets('新进度会重置停滞计时', (tester) async {
    final h = _Harness();
    addTearDown(h.load.dispose);

    h.load.markLoading(true);
    await tester.pump(const Duration(seconds: 10));
    h.load.onProgressChanged(30);
    await tester.pump(const Duration(seconds: 10));
    expect(h.load.loading.value, isTrue, reason: '进度有变化说明仍在推进，不应被误停');

    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(h.load.loading.value, isFalse);
    expect(h.stops, 1);
  });

  testWidgets('刷新键在加载中改做停止，重复点击不再消费', (tester) async {
    final h = _Harness();
    addTearDown(h.load.dispose);

    h.load.markLoading(true);
    expect(await h.load.stopIfLoading(), isTrue);
    expect(h.load.loading.value, isFalse);
    expect(h.stops, 1);
    expect(h.logs.single, '已停止加载');

    expect(await h.load.stopIfLoading(), isFalse);
    expect(h.stops, 1);
  });

  testWidgets('onLoadStop 结束加载并回填标题', (tester) async {
    final h = _Harness();
    addTearDown(h.load.dispose);

    await h.load.onLoadStart(h.web, WebUri('https://example.test/a'));
    await h.load.onLoadStop(h.web, WebUri('https://example.test/a'), () async => '标题');

    expect(h.load.loading.value, isFalse);
    expect(h.refreshed, 1);
    expect(h.titleUrl, 'https://example.test/a');
    expect(h.titleText, '标题');
    expect(h.logs.last, '加载完成');
  });

  testWidgets('渲染进程退出会结束加载并请求重建容器', (tester) async {
    final h = _Harness();
    addTearDown(h.load.dispose);

    h.load.markLoading(true);
    h.load.onRenderProcessGone(RenderProcessGoneDetail(didCrash: true));

    expect(h.load.loading.value, isFalse);
    expect(h.recreated, 1);
    expect(h.logs.single, contains('didCrash=true'));
  });

  testWidgets('渲染进程无响应返回终止动作', (tester) async {
    final h = _Harness();
    addTearDown(h.load.dispose);

    expect(h.load.onRenderProcessUnresponsive(), WebViewRenderProcessAction.TERMINATE);
    expect(h.logs.single, contains('无响应'));
  });

  testWidgets('旧导航在挂起期间被拒绝时不会熄灭新导航的加载状态', (tester) async {
    final h = _Harness();
    addTearDown(h.load.dispose);

    final oldGate = Completer<bool>();
    h.gate.overrideDecision = (url) async {
      if (url.endsWith('/old')) return oldGate.future;
      return true;
    };

    final oldFuture = h.load.onLoadStart(h.web, WebUri('https://example.test/old'));
    await h.load.onLoadStart(h.web, WebUri('https://example.test/new'));
    expect(h.load.loading.value, isTrue);
    expect(h.mainFrameTarget, 'https://example.test/new');

    oldGate.complete(false);
    await oldFuture;

    expect(h.load.loading.value, isTrue);
    expect(h.mainFrameTarget, 'https://example.test/new');
    h.load.finish();
  });
}
