import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:litedl/features/browser/browser_more_sheet.dart';
import 'package:litedl/features/browser/browser_search_engine_dropdown.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 嗅探页单行极简顶栏：后退、前进 + 内嵌清空/刷新的地址栏 + 更多操作按钮。
///
/// 纯展示组件，所有动作由 [BrowserPage] 注入，颜色全部取自 [AppColors]，
/// 避免硬编码白色导致亮色主题下图标隐形。
class BrowserTopBar extends StatelessWidget {
  const BrowserTopBar({
    super.key,
    required this.urlController,
    required this.urlFocusNode,
    required this.desktopUaEnabled,
    this.canGoBack = true,
    this.canGoForward = true,
    required this.sniff,
    required this.onSubmitted,
    required this.onClearUrl,
    required this.onToggleUa,
    required this.onBack,
    required this.onForward,
    required this.onReload,
    required this.onOpenDebug,
    required this.onOpenHistory,
    this.onOpenBookmarks,
    this.searchEngineLabel,
    this.onOpenSearchEngine,
    this.searchEngine = const SearchEngineConfig(),
    this.onSelectSearchEngine,
    this.bookmarkCount = 0,
    this.historyCount = 0,
    this.onOpenMore,
    required this.onOpenDrawer,
    this.tabCount = 1,
    this.onOpenTabs,
  });

  final TextEditingController urlController;
  final FocusNode urlFocusNode;
  final bool desktopUaEnabled;

  /// 网页历史栈是否可回退/前进：不可用时图标置灰，避免点了没反应。
  final bool canGoBack;
  final bool canGoForward;
  final SniffController sniff;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClearUrl;
  final VoidCallback onToggleUa;
  final VoidCallback onBack;
  final VoidCallback onForward;
  final VoidCallback onReload;
  final VoidCallback onOpenDebug;
  final VoidCallback onOpenHistory;
  final VoidCallback? onOpenBookmarks;
  final String? searchEngineLabel;
  final VoidCallback? onOpenSearchEngine;
  final SearchEngineConfig searchEngine;
  final ValueChanged<SearchEngineConfig>? onSelectSearchEngine;
  final int bookmarkCount;
  final int historyCount;
  final Future<void> Function(Future<void> Function() openSheet)? onOpenMore;
  final VoidCallback onOpenDrawer;
  final int tabCount;
  final VoidCallback? onOpenTabs;

  void _openMoreSheet(BuildContext context) {
    Future<void> open() => showBrowserMoreSheet(
          context,
          desktopUaEnabled: desktopUaEnabled,
          sniffCount: sniff.visibleItems.length,
          searchEngineLabel: searchEngineLabel ?? searchEngine.activeLabel,
          bookmarkCount: bookmarkCount,
          historyCount: historyCount,
          onOpenDrawer: onOpenDrawer,
          onToggleUa: onToggleUa,
          onOpenSearchEngine: onOpenSearchEngine,
          onOpenBookmarks: onOpenBookmarks,
          onOpenHistory: onOpenHistory,
          onOpenDebug: onOpenDebug,
        );
    if (onOpenMore != null) {
      onOpenMore!(open);
    } else {
      open();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border(bottom: BorderSide(color: colors.borderHairline)),
      ),
      child: ListenableBuilder(
        listenable: urlFocusNode,
        builder: (context, _) {
          final focused = urlFocusNode.hasFocus;
          return Row(
            children: [
              if (!focused) ...[
                _iconButton(
                  colors: colors,
                  tooltip: '后退',
                  onPressed: onBack,
                  icon: AppIconKind.back,
                  enabled: canGoBack,
                ),
                _iconButton(
                  colors: colors,
                  tooltip: '前进',
                  onPressed: onForward,
                  icon: AppIconKind.back,
                  flip: true,
                  enabled: canGoForward,
                ),
              ],
              Expanded(
                key: const ValueKey('browserAddressArea'),
                child: SizedBox(
                  height: 44,
                  child: _AddressTextField(
                    controller: urlController,
                    focusNode: urlFocusNode,
                    focused: focused,
                    searchEngine: searchEngine,
                    showEngineSelector:
                        focused && onSelectSearchEngine != null,
                    onSelectSearchEngine: onSelectSearchEngine,
                    onSubmitted: onSubmitted,
                    onClearUrl: onClearUrl,
                    onReload: onReload,
                  ),
                ),
              ),
              if (onOpenTabs != null)
                IconButton(
                  key: const Key('browserTabsBtn'),
                  tooltip: '标签页',
                  onPressed: onOpenTabs,
                  padding: EdgeInsets.zero,
                  icon: Container(
                    width: 24,
                    height: 24,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      border: Border.all(color: colors.textPrimary, width: 1.75),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '$tabCount',
                          maxLines: 1,
                          softWrap: false,
                          style: AppTypography.tabular(
                            AppTypography.metaMedium.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                ),
              const SizedBox(width: 2),
              IconButton(
                key: const Key('browserMoreMenuBtn'),
                tooltip: '更多操作',
                onPressed: () => _openMoreSheet(context),
                icon: AppIcon(AppIconKind.more, size: 20, color: colors.textPrimary),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _iconButton({
    required AppColors colors,
    required String tooltip,
    required VoidCallback onPressed,
    required AppIconKind icon,
    bool flip = false,
    bool enabled = true,
  }) {
    final glyph = AppIcon(
      icon,
      size: 20,
      color: enabled ? colors.textPrimary : colors.textMuted.withValues(alpha: 0.45),
    );
    return IconButton(
      tooltip: tooltip,
      onPressed: enabled ? onPressed : null,
      padding: EdgeInsets.zero,
      icon: flip ? Transform.flip(flipX: true, child: glyph) : glyph,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
    );
  }
}

/// 网址输入框：仅在「失焦 → 获焦」时全选，已获焦后单击可按预期定位光标。
///
/// 获焦态左侧嵌入搜索引擎下拉按钮（参考手机 Firefox），右侧保留清空/刷新热区。
class _AddressTextField extends StatefulWidget {
  const _AddressTextField({
    required this.controller,
    required this.focusNode,
    required this.focused,
    required this.searchEngine,
    required this.showEngineSelector,
    required this.onSelectSearchEngine,
    required this.onSubmitted,
    required this.onClearUrl,
    required this.onReload,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool focused;
  final SearchEngineConfig searchEngine;
  final bool showEngineSelector;
  final ValueChanged<SearchEngineConfig>? onSelectSearchEngine;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClearUrl;
  final VoidCallback onReload;

  @override
  State<_AddressTextField> createState() => _AddressTextFieldState();
}

class _AddressTextFieldState extends State<_AddressTextField> {
  bool _wasFocused = false;

  @override
  void initState() {
    super.initState();
    _wasFocused = widget.focusNode.hasFocus;
    widget.focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _AddressTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChanged);
      _wasFocused = widget.focusNode.hasFocus;
      widget.focusNode.addListener(_onFocusChanged);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocusChanged);
    super.dispose();
  }

  void _onFocusChanged() {
    final hasFocus = widget.focusNode.hasFocus;
    if (hasFocus && !_wasFocused) {
      final text = widget.controller.text;
      if (text.isNotEmpty) {
        widget.controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: text.length,
        );
      }
    }
    _wasFocused = hasFocus;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      decoration: BoxDecoration(
        color: colors.bgSecondary,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: widget.focused ? colors.accent : Colors.transparent,
        ),
      ),
      child: Row(
        children: [
          if (widget.showEngineSelector && widget.onSelectSearchEngine != null) ...[
            BrowserSearchEngineDropdown(
              config: widget.searchEngine,
              onSelected: widget.onSelectSearchEngine!,
            ),
            Container(
              width: 1,
              height: 20,
              color: colors.borderHairline,
            ),
          ],
          Expanded(
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: widget.controller,
              builder: (context, value, _) {
                return TextField(
                  controller: widget.controller,
                  focusNode: widget.focusNode,
                  maxLines: 1,
                  textInputAction: TextInputAction.go,
                  onTap: () => SystemChannels.textInput
                      .invokeMethod<void>('TextInput.show')
                      .ignore(),
                  onSubmitted: widget.onSubmitted,
                  style: AppTypography.body.copyWith(color: colors.textPrimary),
                  decoration: InputDecoration(
                    hintText: '输入网址或搜索关键词',
                    hintStyle:
                        AppTypography.body.copyWith(color: colors.textMuted),
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                    filled: false,
                    // 获焦且有内容时显示一键清空，其余状态显示内嵌刷新，热区 44×44。
                    suffixIcon: widget.focusNode.hasFocus && value.text.isNotEmpty
                        ? IconButton(
                            tooltip: '清空地址',
                            onPressed: widget.onClearUrl,
                            padding: EdgeInsets.zero,
                            icon: AppIcon(
                              AppIconKind.close,
                              size: 18,
                              color: colors.textMuted,
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                          )
                        : IconButton(
                            tooltip: '刷新',
                            onPressed: widget.onReload,
                            padding: EdgeInsets.zero,
                            icon: AppIcon(
                              AppIconKind.retry,
                              size: 18,
                              color: colors.textMuted,
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                          ),
                    suffixIconConstraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
