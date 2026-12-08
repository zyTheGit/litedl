import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'package:litedl/features/browser/browser_constants.dart';
import 'package:litedl/features/browser/browser_navigation_gate.dart';
import 'package:litedl/features/browser/sniff_capture_bridge.dart';

/// 加载状态机：进度条可见性、停滞看门狗、渲染进程存活兜底。
///
/// 从 `BrowserPage` 抽出（该文件已到 400 行上限），并把「加载中」从页面
/// 状态改为 [loading] 通知器，看门狗与渲染进程逻辑因此可脱离原生直接单测。
class BrowserLoadHandlers {
  BrowserLoadHandlers({
    required this.navGate,
    required this.currentUrl,
    required this.ignoreBlank,
    required this.onMainFrameStart,
    required this.refreshHistory,
    required this.stopLoading,
    required this.onRendererGone,
    required this.onMainFrameStarted,
    required this.onTitleResolved,
    required this.log,
    required this.isMounted,
    this.stallTimeout = const Duration(seconds: 15),
  });

  final BrowserNavigationGate navGate;
  final String Function() currentUrl;
  final bool Function(WebUri? url) ignoreBlank;

  /// 主文档开始加载：页面更新地址栏与当前地址。
  final void Function(String target) onMainFrameStart;

  final void Function(InAppWebViewController controller) refreshHistory;
  final Future<void> Function() stopLoading;
  final VoidCallback onRendererGone;
  final void Function(String target) onMainFrameStarted;
  final void Function(String url, String? title) onTitleResolved;
  final void Function(String message, [String? detail]) log;
  final bool Function() isMounted;

  /// 进度条可见性；页面用 [ListenableBuilder] 订阅。
  final ValueNotifier<bool> loading = ValueNotifier<bool>(false);

  /// 加载中且进度无变化超过该时长时，自动停止并让出控制权。
  final Duration stallTimeout;

  int _seq = 0;
  Timer? _stallTimer;
  int _lastProgress = -1;

  /// 地址栏输入等「未收到进度事件」的自发起加载也要点亮进度条。
  void markLoading(bool value) {
    if (value == loading.value) return;
    loading.value = value;
    if (value) {
      _lastProgress = -1;
      _armStall();
    } else {
      _stallTimer?.cancel();
    }
  }

  /// 主动结束加载状态（页面关闭、导航被拦截、错误页等）。
  void finish() {
    _seq++;
    markLoading(false);
  }

  /// 顶栏刷新键：加载中即「停止」，返回 `true` 表示已消费本次点击。
  Future<bool> stopIfLoading() async {
    if (!loading.value) return false;
    markLoading(false);
    log('已停止加载');
    await stopLoading();
    return true;
  }

  /// `onLoadStart`：协议白名单与跨站确认的兜底入口。
  Future<void> onLoadStart(
    InAppWebViewController controller,
    WebUri? url,
  ) async {
    if (ignoreBlank(url)) return;
    final target = url?.toString() ?? kBrowserBlankUrl;
    final seq = ++_seq;
    if (!await navGate.onDocumentStart(target, controller)) {
      if (seq == _seq) finish();
      return;
    }
    if (!isMounted() || seq != _seq) return;
    onMainFrameStart(target);
    markLoading(true);
    log('开始加载 ${SniffCaptureBridge.shortenUrl(target)}');
    onMainFrameStarted(target);
  }

  /// `onLoadStop`。标题晚于 `onLoadStart` 才拿到，回填到历史与候选条目。
  Future<void> onLoadStop(
    InAppWebViewController controller,
    WebUri? url,
    Future<String?> Function() title,
  ) async {
    if (ignoreBlank(url)) return;
    finish();
    log('加载完成');
    refreshHistory(controller);
    onTitleResolved(url?.toString() ?? currentUrl(), await title());
  }

  void onProgressChanged(int progress) {
    if (!loading.value) return;
    if (progress >= 100) {
      finish();
      return;
    }
    if (progress == _lastProgress) return;
    _lastProgress = progress;
    _armStall();
  }

  /// 渲染进程无响应：交由系统终止，随后走 `onRenderProcessGone` 重建。
  WebViewRenderProcessAction? onRenderProcessUnresponsive() {
    log('WebView 渲染进程无响应，终止并重建');
    return WebViewRenderProcessAction.TERMINATE;
  }

  void onRenderProcessGone(RenderProcessGoneDetail detail) {
    log('WebView 渲染进程已退出，重建容器', 'didCrash=${detail.didCrash}');
    finish();
    onRendererGone();
  }

  void _armStall() {
    _stallTimer?.cancel();
    _stallTimer = Timer(stallTimeout, _onStall);
  }

  Future<void> _onStall() async {
    if (!loading.value) return;
    markLoading(false);
    log('加载停滞超过 ${stallTimeout.inSeconds} 秒，已自动停止，可点刷新重试');
    await stopLoading();
  }

  void dispose() {
    _stallTimer?.cancel();
    loading.dispose();
  }
}
