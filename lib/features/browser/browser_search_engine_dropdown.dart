import 'package:flutter/material.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:litedl/features/browser/custom_search_engine_dialog.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';
import 'package:litedl/shared/widgets/search_engine_icon.dart';

/// 地址栏聚焦态的搜索引擎下拉切换（参考手机 Firefox）：
/// 点击引擎图标/名称在地址栏下方展开菜单，选中后立即持久化；下拉层不抢占输入焦点，
/// 键盘保持弹起且输入框光标/选区不丢失。选择「自定义」会打开新增/编辑引擎弹框。
class BrowserSearchEngineDropdown extends StatefulWidget {
  const BrowserSearchEngineDropdown({
    super.key,
    required this.config,
    required this.onSelected,
  });

  final SearchEngineConfig config;
  final ValueChanged<SearchEngineConfig> onSelected;

  @override
  State<BrowserSearchEngineDropdown> createState() =>
      _BrowserSearchEngineDropdownState();
}

class _BrowserSearchEngineDropdownState
    extends State<BrowserSearchEngineDropdown> {
  final OverlayPortalController _portal = OverlayPortalController();
  final LayerLink _link = LayerLink();
  bool _open = false;

  void _toggle() {
    if (_open) {
      _close();
    } else {
      setState(() => _open = true);
      _portal.show();
    }
  }

  void _close() {
    if (!_open) return;
    setState(() => _open = false);
    _portal.hide();
  }

  Future<void> _select(SearchEngineMode mode) async {
    _close();
    if (mode == SearchEngineMode.custom) {
      final initial = widget.config;
      final onSelected = widget.onSelected;
      final result = await showCustomSearchEngineDialog(
        context,
        initial: initial,
      );
      if (result == null || result == initial) return;
      onSelected(result);
      return;
    }
    if (mode != widget.config.mode) {
      widget.onSelected(widget.config.copyWith(mode: mode));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: _buildOverlay,
      child: CompositedTransformTarget(
        link: _link,
        child: Tooltip(
          message: '切换搜索引擎',
          child: InkWell(
            key: const Key('searchEngineDropdownBtn'),
            onTap: _toggle,
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(9),
            ),
            child: SizedBox(
              height: 44,
              child: Padding(
                padding: const EdgeInsets.only(left: 10, right: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SearchEngineIcon(
                      key: const Key('searchEngineTriggerIcon'),
                      config: widget.config,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 76),
                      child: Text(
                        widget.config.activeShortLabel,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.metaMedium.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    AppIcon(
                      _open ? AppIconKind.chevronUp : AppIconKind.chevronDown,
                      size: 16,
                      color: colors.textMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverlay(BuildContext overlayContext) {
    final colors = overlayContext.appColors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final fallback = MediaQuery.sizeOf(context);
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : fallback.width;
        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : fallback.height;
        return SizedBox(
          width: width,
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  key: const Key('searchEngineDropdownBarrier'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _close,
                  child: const ColoredBox(color: Colors.transparent),
                ),
              ),
              Positioned.fill(
                child: CompositedTransformFollower(
                  link: _link,
                  showWhenUnlinked: false,
                  targetAnchor: Alignment.bottomLeft,
                  followerAnchor: Alignment.topLeft,
                  offset: const Offset(0, 6),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: _buildMenu(colors),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMenu(AppColors colors) {
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 176,
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: colors.bgSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.borderHairline),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final mode in SearchEngineMode.values)
              _EngineOption(
                key: ValueKey('searchEngineOption_${mode.wire}'),
                config: widget.config.copyWith(mode: mode),
                label: mode == SearchEngineMode.custom
                    ? SearchEngineMode.custom.label
                    : mode.label,
                selected: mode == widget.config.mode,
                onTap: () => _select(mode),
              ),
          ],
        ),
      ),
    );
  }
}

class _EngineOption extends StatelessWidget {
  const _EngineOption({
    super.key,
    required this.config,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final SearchEngineConfig config;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 44,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              SearchEngineIcon(config: config, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyMedium.copyWith(
                    color: selected ? colors.accent : colors.textPrimary,
                  ),
                ),
              ),
              if (selected)
                AppIcon(AppIconKind.check, size: 18, color: colors.accent),
            ],
          ),
        ),
      ),
    );
  }
}
