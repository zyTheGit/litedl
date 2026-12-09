import 'dart:async';

import 'package:flutter/material.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/shared/theme/app_theme.dart';

/// 侧边贴边半隐「小耳朵」嗅探挂件。
///
/// - 0 结果时完全隐藏，零遮挡、不拦截底层页面触摸；
/// - 捕获新资源或切回嗅探页时从侧边探头展示 [dockDelay]，随后自动缩成贴边半隐小耳朵；
/// - 支持鼠标悬停探出、轻点一步打开嗅探抽屉，以及 2D 拖拽后自动吸附左右屏幕边缘。
class SniffFloatingPill extends StatefulWidget {
  const SniffFloatingPill({
    super.key,
    required this.sniff,
    required this.onTap,
    this.isActive = true,
    this.dockDelay = const Duration(milliseconds: 2600),
    this.hoverExitDelay = const Duration(milliseconds: 900),
  });

  final SniffController sniff;
  final VoidCallback onTap;
  final bool isActive;
  final Duration dockDelay;
  final Duration hoverExitDelay;

  @override
  State<SniffFloatingPill> createState() => _SniffFloatingPillState();
}

class _SniffFloatingPillState extends State<SniffFloatingPill> {
  static const double _pillHeight = 44.0;
  static const double _defaultBottom = 84.0;
  static const double _minVerticalMargin = 16.0;
  static const double _fallbackWidth = 88.0;

  final GlobalKey _pillKey = GlobalKey();
  Timer? _dockTimer;
  int _lastCount = 0;
  bool _docked = false;
  bool _hovered = false;
  bool _dragging = false;
  bool _snappedRight = true;
  double? _dragLeft;
  double _bottom = _defaultBottom;

  @override
  void initState() {
    super.initState();
    _lastCount = widget.sniff.visibleItems.length;
    widget.sniff.addListener(_onSniffChanged);
    if (widget.isActive && _lastCount > 0) {
      _scheduleDock(widget.dockDelay);
    }
  }

  @override
  void didUpdateWidget(covariant SniffFloatingPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sniff != widget.sniff) {
      oldWidget.sniff.removeListener(_onSniffChanged);
      widget.sniff.addListener(_onSniffChanged);
      _lastCount = widget.sniff.visibleItems.length;
    }
    if (!oldWidget.isActive && widget.isActive) {
      if (widget.sniff.visibleItems.isNotEmpty) {
        _peek(widget.dockDelay);
      }
    } else if (oldWidget.isActive && !widget.isActive) {
      _cancelTimer();
    }
  }

  @override
  void dispose() {
    _cancelTimer();
    widget.sniff.removeListener(_onSniffChanged);
    super.dispose();
  }

  void _cancelTimer() {
    _dockTimer?.cancel();
    _dockTimer = null;
  }

  void _scheduleDock(Duration delay) {
    _cancelTimer();
    if (_hovered || _dragging) return;
    _dockTimer = Timer(delay, () {
      _dockTimer = null;
      if (!mounted || _hovered || _dragging) return;
      if (widget.sniff.visibleItems.isEmpty || _docked) return;
      setState(() => _docked = true);
    });
  }

  void _peek(Duration delay) {
    _cancelTimer();
    if (_docked && mounted) {
      setState(() => _docked = false);
    }
    _scheduleDock(delay);
  }

  void _onSniffChanged() {
    if (!mounted) return;
    final count = widget.sniff.visibleItems.length;
    final prev = _lastCount;
    _lastCount = count;
    if (count == 0) {
      _cancelTimer();
      setState(() => _docked = false);
      return;
    }
    if (count != prev) {
      setState(() => _docked = false);
      _scheduleDock(widget.dockDelay);
    } else {
      setState(() {});
    }
  }

  double _currentPillWidth() {
    final box = _pillKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) return box.size.width;
    return _fallbackWidth;
  }

  double _resolvedBottom(double maxH) {
    final maxB = (maxH - _pillHeight - _minVerticalMargin)
        .clamp(_minVerticalMargin, maxH);
    return _bottom.clamp(_minVerticalMargin, maxB);
  }

  double _alignmentX(double maxW, double pillW) {
    if (!_dragging || _dragLeft == null) {
      return _snappedRight ? 1.0 : -1.0;
    }
    final avail = (maxW - pillW).clamp(0.0, maxW);
    if (avail <= 0) return _snappedRight ? 1.0 : -1.0;
    return ((_dragLeft! / avail) * 2.0 - 1.0).clamp(-1.0, 1.0);
  }

  void _onHoverEnter() {
    _cancelTimer();
    setState(() {
      _hovered = true;
      _docked = false;
    });
  }

  void _onHoverExit() {
    setState(() => _hovered = false);
    if (widget.sniff.visibleItems.isNotEmpty) {
      _scheduleDock(widget.hoverExitDelay);
    }
  }

  void _onPanStart(double maxW, double bottom) {
    _cancelTimer();
    final curW = _currentPillWidth();
    final maxL = (maxW - curW).clamp(0.0, maxW);
    setState(() {
      _dragging = true;
      _docked = false;
      _dragLeft ??= _snappedRight ? maxL : 0.0;
      _bottom = bottom;
    });
  }

  void _onPanUpdate(DragUpdateDetails details, double maxW, double maxH) {
    final curW = _currentPillWidth();
    final maxL = (maxW - curW).clamp(0.0, maxW);
    final maxB = (maxH - _pillHeight - _minVerticalMargin)
        .clamp(_minVerticalMargin, maxH);
    setState(() {
      final curL = _dragLeft ?? (_snappedRight ? maxL : 0.0);
      _dragLeft = (curL + details.delta.dx).clamp(0.0, maxL);
      _bottom = (_bottom - details.delta.dy).clamp(_minVerticalMargin, maxB);
    });
  }

  void _onPanEnd(double maxW) {
    final curW = _currentPillWidth();
    final curL = _dragLeft ?? (_snappedRight ? (maxW - curW).clamp(0.0, maxW) : 0.0);
    final centerX = curL + curW / 2;
    final snapRight = centerX >= maxW / 2;
    setState(() {
      _dragging = false;
      _docked = false;
      _snappedRight = snapRight;
      _dragLeft = null;
    });
    _scheduleDock(const Duration(milliseconds: 2400));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.sniff,
      builder: (context, _) {
        final count = widget.sniff.visibleItems.length;
        if (count == 0) return const SizedBox.shrink();

        return LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            final maxH = constraints.maxHeight;
            final bottom = _resolvedBottom(maxH);
            final pillW = _currentPillWidth();
            final alignX = _alignmentX(maxW, pillW);
            final expanded = !_docked || _dragging || _hovered;

            return Stack(
              children: [
                AnimatedPositioned(
                  duration: _dragging
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  left: 0,
                  right: 0,
                  bottom: bottom,
                  child: AnimatedAlign(
                    duration: _dragging
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment(alignX, 0),
                    child: MouseRegion(
                      onEnter: (_) => _onHoverEnter(),
                      onExit: (_) => _onHoverExit(),
                      child: GestureDetector(
                        key: const Key('sniffFloatingPill'),
                        onTap: widget.onTap,
                        onPanStart: (_) => _onPanStart(maxW, bottom),
                        onPanUpdate: (d) => _onPanUpdate(d, maxW, maxH),
                        onPanEnd: (_) => _onPanEnd(maxW),
                        onPanCancel: () {
                          setState(() {
                            _dragging = false;
                            _dragLeft = null;
                          });
                          _scheduleDock(widget.dockDelay);
                        },
                        child: _DockedPillBody(
                          pillKey: _pillKey,
                          height: _pillHeight,
                          count: count,
                          expanded: expanded,
                          dragging: _dragging,
                          snappedRight: _snappedRight,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _DockedPillBody extends StatelessWidget {
  const _DockedPillBody({
    required this.pillKey,
    required this.height,
    required this.count,
    required this.expanded,
    required this.dragging,
    required this.snappedRight,
  });

  final GlobalKey pillKey;
  final double height;
  final int count;
  final bool expanded;
  final bool dragging;
  final bool snappedRight;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = dragging
        ? BorderRadius.circular(22)
        : (snappedRight
            ? const BorderRadius.horizontal(left: Radius.circular(22))
            : const BorderRadius.horizontal(right: Radius.circular(22)));
    final padding = expanded
        ? (snappedRight
            ? const EdgeInsets.fromLTRB(12, 0, 11, 0)
            : const EdgeInsets.fromLTRB(11, 0, 12, 0))
        : (snappedRight
            ? const EdgeInsets.fromLTRB(10, 0, 8, 0)
            : const EdgeInsets.fromLTRB(8, 0, 10, 0));

    final dot = Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        color: colors.onAccent,
        shape: BoxShape.circle,
      ),
    );
    final label = AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: expanded
          ? Padding(
              padding: EdgeInsets.only(
                left: snappedRight ? 0 : 4,
                right: snappedRight ? 4 : 0,
              ),
              child: Text(
                '嗅探',
                maxLines: 1,
                softWrap: false,
                style: AppTypography.metaSemiBold.copyWith(
                  color: colors.onAccent,
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
    final countText = Text(
      '$count',
      maxLines: 1,
      softWrap: false,
      style: AppTypography.tabular(
        AppTypography.metaSemiBold.copyWith(color: colors.onAccent),
      ),
    );

    final children = snappedRight
        ? [dot, const SizedBox(width: 6), label, countText]
        : [countText, label, const SizedBox(width: 6), dot];

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: expanded ? 1.0 : 0.78,
      child: Material(
        key: pillKey,
        color: colors.accent,
        elevation: expanded ? 4 : 2,
        shadowColor: const Color(0x380F172A),
        borderRadius: radius,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          height: height,
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: colors.onAccent.withValues(alpha: 0.18),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        ),
      ),
    );
  }
}
