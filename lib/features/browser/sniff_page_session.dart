import 'package:litedl/core/storage/browser_history_log.dart';
import 'package:litedl/features/browser/sniff_controller.dart';

/// 收口一次主文档加载的生命周期：
/// - 新页面/刷新开始时作废旧页面的嗅探结果，避免候选列表跨页残留；
/// - 记录访问到历史，并在标题晚到时回填到历史与已捕获条目；
/// - 关闭页面时清空候选与当前标题。
class SniffPageSession {
  SniffPageSession({required this.sniff, required this.history});

  final SniffController sniff;
  final BrowserHistoryLog history;

  String _pageTitle = '';

  /// 当前文档的真实标题（`onLoadStop` 前为空）。
  String get pageTitle => _pageTitle;

  /// 主文档开始加载（含刷新）：上一页的候选一律作废。
  void onMainFrameStarted(String url) {
    _pageTitle = '';
    sniff.startPage(url);
    history.record(url);
  }

  /// 标题晚于开始加载到达：回填到访问历史与同页已捕获条目上。
  void onTitleResolved(String url, String? title) {
    final trimmed = (title ?? '').trim();
    if (trimmed.isEmpty) return;
    _pageTitle = trimmed;
    history.updateTitle(url, trimmed);
    sniff.updatePageTitle(url, trimmed);
  }

  /// 页面内跳转（SPA 路由/链接）：算一次新访问，但不清空已捕获结果。
  void onInPageVisit(String url) => history.record(url);

  void onPageClosed() {
    _pageTitle = '';
    sniff.clearAll();
  }
}
