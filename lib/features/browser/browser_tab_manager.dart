import 'package:litedl/features/browser/browser_tab.dart';
import 'package:litedl/features/browser/browser_tabs_sheet.dart';

/// 多标签页顺序与活跃索引管理：只负责集合状态，WebView/嗅探资源归各 [BrowserTab] 所有。
class BrowserTabManager {
  final List<BrowserTab> tabs = [];
  int activeIndex = 0;
  int _nextSeq = 1;

  BrowserTab? get active =>
      activeIndex >= 0 && activeIndex < tabs.length ? tabs[activeIndex] : null;

  String nextId() => 'tab_${_nextSeq++}';

  void add(BrowserTab tab, {bool activate = true}) {
    tabs.add(tab);
    if (activate) activeIndex = tabs.length - 1;
  }

  bool select(String id) {
    final index = tabs.indexWhere((tab) => tab.id == id);
    if (index < 0 || index == activeIndex) return false;
    activeIndex = index;
    return true;
  }

  BrowserTab? removeAt(int index) {
    if (index < 0 || index >= tabs.length) return null;
    final tab = tabs.removeAt(index);
    if (index < activeIndex) {
      activeIndex--;
    } else if (activeIndex >= tabs.length) {
      activeIndex = tabs.length - 1;
    }
    return tab;
  }

  BrowserTab? removeById(String id) {
    final index = tabs.indexWhere((tab) => tab.id == id);
    return index < 0 ? null : removeAt(index);
  }

  List<BrowserTabInfo> infos() => [
        for (var i = 0; i < tabs.length; i++)
          BrowserTabInfo(
            id: tabs[i].id,
            title: tabs[i].displayTitle,
            url: tabs[i].currentUrl,
            isActive: i == activeIndex,
          ),
      ];

  void clear() => tabs.clear();
}
