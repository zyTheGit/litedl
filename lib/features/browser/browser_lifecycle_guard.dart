import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// 嗅探页可见性与前后台判据：仅在停留在嗅探 Tab、无遮挡抽屉且应用处于前台恢复态时允许 WebView 活跃。
bool shouldBrowserWebViewRun({
  required bool tabActive,
  required AppLifecycleState appState,
  bool overlayOpen = false,
}) {
  return tabActive && !overlayOpen && appState == AppLifecycleState.resumed;
}

/// WebView 休眠/恢复控制抽象，便于在无原生 WebView 环境下进行状态机单测。
abstract class BrowserWebViewControl {
  Future<void> pauseMedia();
  Future<void> pause();
  Future<void> pauseTimers();
  Future<void> resumeTimers();
  Future<void> resume();
}

/// 基于 `InAppWebViewController` 的生产适配器。
class InAppWebViewControl implements BrowserWebViewControl {
  const InAppWebViewControl(this._web);

  static const String _pauseMediaJs =
      "(function(){try{document.querySelectorAll('video,audio').forEach(function(m){try{m.pause();}catch(e){}});}catch(e){}})();";

  final InAppWebViewController _web;

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {}
  }

  @override
  Future<void> pauseMedia() =>
      _guard(() => _web.evaluateJavascript(source: _pauseMediaJs));

  @override
  Future<void> pause() => _guard(_web.pause);

  @override
  Future<void> pauseTimers() => _guard(_web.pauseTimers);

  @override
  Future<void> resumeTimers() => _guard(_web.resumeTimers);

  @override
  Future<void> resume() => _guard(_web.resume);
}

/// 协调 Tab 切换与系统前后台切换：离开嗅探页或退到后台时冻结 WebView 媒体与 JS 定时器。
class BrowserLifecycleGuard with WidgetsBindingObserver {
  BrowserLifecycleGuard({
    required this.isTabActive,
    required this.control,
    this.isOverlayOpen,
    this.onAppPaused,
  }) : _appState = WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;

  final bool Function() isTabActive;
  final BrowserWebViewControl? Function() control;
  final bool Function()? isOverlayOpen;
  final VoidCallback? onAppPaused;

  AppLifecycleState _appState;
  bool _suspended = false;

  bool get isSuspended => _suspended;

  void attach() {
    WidgetsBinding.instance.addObserver(this);
  }

  void detach() {
    WidgetsBinding.instance.removeObserver(this);
    _suspended = false;
  }

  void reset() {
    _suspended = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appState = state;
    if (state == AppLifecycleState.paused) {
      onAppPaused?.call();
    }
    unawaited(sync());
  }

  Future<void> sync() async {
    final c = control();
    if (c == null) {
      _suspended = false;
      return;
    }
    final shouldRun = shouldBrowserWebViewRun(
      tabActive: isTabActive(),
      appState: _appState,
      overlayOpen: isOverlayOpen?.call() ?? false,
    );
    if (!shouldRun && !_suspended) {
      _suspended = true;
      await c.pauseMedia();
      await c.pause();
      await c.pauseTimers();
      return;
    }
    if (shouldRun && _suspended) {
      _suspended = false;
      await c.resumeTimers();
      await c.resume();
    }
  }
}
