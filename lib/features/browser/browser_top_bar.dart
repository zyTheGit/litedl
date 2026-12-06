import 'package:flutter/material.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 嗅探页顶栏：后退/前进/网址栏/刷新 + 手机·桌面版切换 + 关闭页面 + 浏览记录 + 调试入口 + 嗅探计数。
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
    this.canClosePage = false,
    required this.sniff,
    required this.onSubmitted,
    required this.onClearUrl,
    required this.onClosePage,
    required this.onToggleUa,
    required this.onBack,
    required this.onForward,
    required this.onReload,
    required this.onOpenDebug,
    required this.onOpenHistory,
    required this.onOpenDrawer,
  });

  final TextEditingController urlController;
  final FocusNode urlFocusNode;
  final bool desktopUaEnabled;

  /// 网页历史栈是否可回退/前进：不可用时图标置灰，避免点了没反应。
  final bool canGoBack;
  final bool canGoForward;

  /// 当前是否有已加载的页面（判据是页面状态，不是地址栏文本）。
  ///
  /// 用地址栏文本做开关会误伤：用户清空地址准备重输时，页面明明还在，
  /// 关闭按钮却跟着变灰；反过来清空不会主动重建整条顶栏，按钮状态也会滞后。
  final bool canClosePage;
  final SniffController sniff;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClearUrl;

  /// 关闭当前页面（回空白文档）；地址栏为空时按钮置灰。
  final VoidCallback onClosePage;
  final VoidCallback onToggleUa;
  final VoidCallback onBack;
  final VoidCallback onForward;
  final VoidCallback onReload;
  final VoidCallback onOpenDebug;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenDrawer;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border(bottom: BorderSide(color: colors.borderHairline)),
      ),
      child: Column(
        children: [
          Row(
            children: [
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
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: urlController,
                    builder: (context, value, _) {
                      return TextField(
                        controller: urlController,
                        focusNode: urlFocusNode,
                        maxLines: 1,
                        textInputAction: TextInputAction.go,
                        onSubmitted: onSubmitted,
                        // 点进来即全选，直接输入就能覆盖旧地址（浏览器惯例）。
                        onTap: () {
                          final text = urlController.text;
                          if (text.isEmpty) return;
                          urlController.selection = TextSelection(
                            baseOffset: 0,
                            extentOffset: text.length,
                          );
                        },
                        style:
                            AppTypography.body.copyWith(color: colors.textPrimary),
                        decoration: InputDecoration(
                          hintText: '输入网址或搜索关键词',
                          hintStyle: AppTypography.body
                              .copyWith(color: colors.textMuted),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                              vertical: 10, horizontal: 12),
                          filled: true,
                          fillColor: colors.bgSecondary,
                          // 有内容时出现一键清空，热区 44×44。
                          suffixIcon: value.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: '清空地址',
                                  onPressed: onClearUrl,
                                  padding: EdgeInsets.zero,
                                  icon: AppIcon(
                                    AppIconKind.close,
                                    size: 18,
                                    color: colors.textMuted,
                                  ),
                                  constraints: const BoxConstraints(
                                      minWidth: 44, minHeight: 44),
                                ),
                          suffixIconConstraints: const BoxConstraints(
                              minWidth: 44, minHeight: 44),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: colors.accent),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              _iconButton(
                colors: colors,
                tooltip: '刷新',
                onPressed: onReload,
                icon: AppIconKind.retry,
              ),
              const SizedBox(width: 4),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Row(
              children: [
                SizedBox(
                  height: 44,
                  child: TextButton.icon(
                    onPressed: onToggleUa,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.textPrimary,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    icon: AppIcon(
                      AppIconKind.globe,
                      size: 18,
                      color: colors.textPrimary,
                    ),
                    label: Text(
                      desktopUaEnabled ? '桌面版' : '手机版',
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.metaMedium.copyWith(
                          color: colors.textPrimary),
                    ),
                  ),
                ),
                const Spacer(),
                _iconButton(
                  colors: colors,
                  tooltip: '关闭页面',
                  onPressed: onClosePage,
                  icon: AppIconKind.close,
                  enabled: canClosePage,
                ),
                const SizedBox(width: 4),
                _iconButton(
                  colors: colors,
                  tooltip: '浏览记录',
                  onPressed: onOpenHistory,
                  icon: AppIconKind.clock,
                ),
                const SizedBox(width: 4),
                _iconButton(
                  colors: colors,
                  tooltip: '调试诊断',
                  onPressed: onOpenDebug,
                  icon: AppIconKind.more,
                ),
                const SizedBox(width: 4),
                ListenableBuilder(
                  listenable: sniff,
                  builder: (context, _) {
                    final count = sniff.visibleItems.length;
                    final tint = count > 0 ? colors.accent : colors.textMuted;
                    return SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        onPressed: onOpenDrawer,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: tint,
                          side: BorderSide(color: colors.borderHairline),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          '嗅探结果 ($count)',
                          maxLines: 1,
                          softWrap: false,
                          style: AppTypography.metaMedium.copyWith(color: tint),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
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
      icon: flip ? Transform.flip(flipX: true, child: glyph) : glyph,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
    );
  }
}
