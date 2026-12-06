import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// WebView 下拉刷新封装：在无原生 WebView 平台（Widget 测试）下自动降级为空实现。
class BrowserPullRefresh {
  BrowserPullRefresh({
    required Color color,
    required Color backgroundColor,
    required VoidCallback onRefresh,
  }) : controller = InAppWebViewPlatform.instance == null
            ? null
            : PullToRefreshController(
                settings: PullToRefreshSettings(
                  color: color,
                  backgroundColor: backgroundColor,
                ),
                onRefresh: onRefresh,
              );

  final PullToRefreshController? controller;

  Future<void> updateColors(Color color, Color backgroundColor) async {
    final c = controller;
    if (c == null) return;
    try {
      await c.setColor(color);
      await c.setBackgroundColor(backgroundColor);
    } catch (_) {}
  }

  void endRefreshing() {
    final c = controller;
    if (c == null) return;
    unawaited(c.endRefreshing().catchError((_) {}));
  }

  void dispose() {
    controller?.dispose();
  }
}
