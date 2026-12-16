import 'package:flutter/material.dart';
import 'package:litedl/features/browser/browser_bookmarks_sheet.dart';
import 'package:litedl/features/browser/browser_constants.dart';
import 'package:litedl/features/browser/browser_history_sheet.dart';
import 'package:litedl/features/browser/browser_more_sheet.dart';
import 'package:litedl/features/browser/browser_tab.dart';
import 'package:litedl/features/browser/sniff_debug_page.dart';
import 'package:litedl/features/browser/sniff_drawer.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';

/// 嗅探页浮层入口集合：把书签/历史/引擎/嗅探/调试面板的参数装配从页面状态中拆出。
Future<String?> pickBrowserBookmark(
  BuildContext context,
  DownloadsController controller, {
  String? currentUrl,
  required String currentTitle,
}) =>
    showBrowserBookmarksSheet(
      context,
      controller.browserBookmarks,
      currentUrl: currentUrl,
      currentTitle: currentTitle,
    );

Future<void> openBrowserSearchEngineSheet(
  BuildContext context,
  DownloadsController controller,
) =>
    showSearchEngineSheet(context, controller);

Future<void> openBrowserHistorySheet(
  BuildContext context,
  DownloadsController controller,
  ValueChanged<String> onOpen,
) =>
    showBrowserHistorySheet(
      context,
      history: controller.browserHistory,
      onOpen: onOpen,
    );

void openSniffDebugPage(BuildContext context, BrowserTab tab) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SniffDebugPage(
        log: tab.debugLog,
        sniff: tab.sniff,
        web: tab.web,
        currentUrl: tab.currentUrl,
        uaLabel: tab.desktopUaEnabled ? '桌面版' : '手机版',
        uaValue: tab.desktopUaEnabled ? kDesktopUserAgent : kMobileUserAgent,
      ),
    ),
  );
}

Future<void> openSniffPanel(
  BuildContext context,
  BrowserTab tab,
  DownloadsController controller,
) =>
    showSniffDrawer(context, sniff: tab.sniff, downloads: controller);
