import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/utils/formatters.dart';

/// 计算横向滑动手势对应的目标播放位置（按宽度自适应 15s～90s 跨度并钳制在有效时长内）。
Duration computeSwipeSeekTarget({
  required Duration startPosition,
  required Duration duration,
  required double dragDx,
  required double width,
}) {
  if (duration <= Duration.zero || width <= 0) return startPosition;
  final spanMs = duration.inMilliseconds.toDouble().clamp(15000.0, 90000.0);
  final targetMs = (startPosition.inMilliseconds + (dragDx / width) * spanMs)
      .round()
      .clamp(0, duration.inMilliseconds);
  return Duration(milliseconds: targetMs);
}

/// 播放器画布手势层：点击透传 [onTap]，横向滑动实时预览目标时间并在松手后提交 `seekTo`。
/// 纵向滑动按起手所在半屏回调 [onVerticalDragStart] 等（左亮度 / 右音量由调用方接）。
class PlayerSwipeSeekLayer extends StatefulWidget {
  const PlayerSwipeSeekLayer({
    super.key,
    this.gestureKey,
    required this.position,
    required this.duration,
    required this.enabled,
    this.onTap,
    this.onDoubleTapZone,
    this.onLongPressSpeed,
    this.onPreviewMsChanged,
    required this.onSeekCommit,
    this.onVerticalDragStart,
    this.onVerticalDragUpdate,
    this.onVerticalDragEnd,
    this.verticalEdgeExclusionTop = 48.0,
    this.verticalEdgeExclusionBottom = 36.0,
    required this.child,
  });

  final Key? gestureKey;
  final Duration position;
  final Duration duration;
  final bool enabled;
  final VoidCallback? onTap;

  /// 双击区域：-1 左半区快退、0 中区播放/暂停、1 右半区快进。
  final ValueChanged<int>? onDoubleTapZone;

  /// 长按临时倍速状态变化：true 开始、false 结束。
  final ValueChanged<bool>? onLongPressSpeed;
  final ValueChanged<double?>? onPreviewMsChanged;
  final ValueChanged<Duration> onSeekCommit;

  /// 纵向拖动开始：参数为是否左半屏。
  final ValueChanged<bool>? onVerticalDragStart;

  /// 纵向拖动更新：参数为本次 dy（向上为负）与是否左半屏。
  final void Function(double dy, bool leftHalf)? onVerticalDragUpdate;
  final VoidCallback? onVerticalDragEnd;

  /// 顶部/底部系统手势保护区高度（避开状态栏下拉与底部导航手势）。
  final double verticalEdgeExclusionTop;
  final double verticalEdgeExclusionBottom;
  final Widget child;

  @override
  State<PlayerSwipeSeekLayer> createState() => _PlayerSwipeSeekLayerState();
}

class _PlayerSwipeSeekLayerState extends State<PlayerSwipeSeekLayer> {
  bool _dragging = false;
  Duration _startPosition = Duration.zero;
  double _dragDx = 0;
  double _previewMs = 0;
  double _layerWidth = 0;
  double _layerHeight = 0;
  double? _verticalDownY;
  bool _verticalIgnored = false;
  bool _verticalLeft = false;
  double? _tapDownX;
  DateTime? _lastTapAt;
  double? _lastTapX;
  bool _longPressActive = false;

  bool get _canSeek => widget.enabled && widget.duration > Duration.zero;

  void _handleTap() {
    final now = DateTime.now();
    final dx = _tapDownX;
    final lastAt = _lastTapAt;
    final lastX = _lastTapX;
    if (widget.enabled &&
        widget.onDoubleTapZone != null &&
        dx != null &&
        lastAt != null &&
        lastX != null &&
        now.difference(lastAt) <= const Duration(milliseconds: 280) &&
        (dx - lastX).abs() <= 48) {
      _lastTapAt = null;
      _lastTapX = null;
      final ratio = _layerWidth > 0 ? dx / _layerWidth : 0.5;
      final zone = ratio < 0.33 ? -1 : (ratio > 0.67 ? 1 : 0);
      widget.onDoubleTapZone!(zone);
      return;
    }
    _lastTapAt = now;
    _lastTapX = dx;
    widget.onTap?.call();
  }

  void _handleLongPressStart(LongPressStartDetails _) {
    if (!widget.enabled || widget.onLongPressSpeed == null) return;
    _longPressActive = true;
    widget.onLongPressSpeed!(true);
  }

  void _handleLongPressEnd() {
    if (!_longPressActive) return;
    _longPressActive = false;
    widget.onLongPressSpeed?.call(false);
  }

  void _onVerticalDown(DragDownDetails details) {
    _verticalDownY = details.localPosition.dy;
  }

  void _onVerticalStart(DragStartDetails details) {
    final startY = _verticalDownY ?? details.localPosition.dy;
    _verticalDownY = null;
    if (_layerHeight > 0) {
      final viewPadding = MediaQuery.viewPaddingOf(context);
      final topZone = math.max(widget.verticalEdgeExclusionTop, viewPadding.top + 16.0)
          .clamp(0.0, _layerHeight * 0.25);
      final bottomZone = math.max(widget.verticalEdgeExclusionBottom, viewPadding.bottom + 12.0)
          .clamp(0.0, _layerHeight * 0.2);
      if (startY <= topZone || startY >= _layerHeight - bottomZone) {
        _verticalIgnored = true;
        return;
      }
    }
    _verticalIgnored = false;
    _verticalLeft = details.localPosition.dx < _layerWidth / 2;
    widget.onVerticalDragStart?.call(_verticalLeft);
  }

  void _onVerticalUpdate(DragUpdateDetails details) {
    if (_verticalIgnored) return;
    widget.onVerticalDragUpdate?.call(details.delta.dy, _verticalLeft);
  }

  void _onVerticalEnd() {
    _verticalDownY = null;
    if (_verticalIgnored) {
      _verticalIgnored = false;
      return;
    }
    widget.onVerticalDragEnd?.call();
  }

  void _onDragStart(DragStartDetails _) {
    if (!_canSeek) return;
    _startPosition = widget.position;
    _dragDx = 0;
    _previewMs = widget.position.inMilliseconds.toDouble();
    setState(() => _dragging = true);
    widget.onPreviewMsChanged?.call(_previewMs);
  }

  void _onDragUpdate(DragUpdateDetails details, double width) {
    if (!_dragging || !_canSeek) return;
    _dragDx += details.delta.dx;
    final target = computeSwipeSeekTarget(
      startPosition: _startPosition,
      duration: widget.duration,
      dragDx: _dragDx,
      width: width,
    );
    _previewMs = target.inMilliseconds.toDouble();
    setState(() {});
    widget.onPreviewMsChanged?.call(_previewMs);
  }

  void _onDragEnd(double width) {
    if (!_dragging) return;
    final target = _canSeek
        ? computeSwipeSeekTarget(
            startPosition: _startPosition,
            duration: widget.duration,
            dragDx: _dragDx,
            width: width,
          )
        : null;
    setState(() => _dragging = false);
    widget.onPreviewMsChanged?.call(null);
    if (target != null) {
      widget.onSeekCommit(target);
    }
  }

  void _onDragCancel() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    widget.onPreviewMsChanged?.call(null);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        _layerWidth = width;
        _layerHeight = constraints.maxHeight;
        final deltaSec = ((_previewMs - _startPosition.inMilliseconds) / 1000).round();
        final deltaText = deltaSec >= 0 ? '+${deltaSec}s' : '${deltaSec}s';
        return GestureDetector(
          key: widget.gestureKey,
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _tapDownX = d.localPosition.dx,
          onTap: _handleTap,
          onLongPressStart:
              widget.onLongPressSpeed == null ? null : _handleLongPressStart,
          onLongPressEnd:
              widget.onLongPressSpeed == null ? null : (_) => _handleLongPressEnd(),
          onLongPressCancel:
              widget.onLongPressSpeed == null ? null : _handleLongPressEnd,
          onHorizontalDragStart: _onDragStart,
          onHorizontalDragUpdate: (d) => _onDragUpdate(d, width),
          onHorizontalDragEnd: (_) => _onDragEnd(width),
          onHorizontalDragCancel: _onDragCancel,
          // 显式注册纵向手势参与竞技场：否则斜向滑动会先满足横向阈值被判成
          // 拖动进度；纵向拖动固定不进 seek，交给亮度/音量回调。
          onVerticalDragDown: _onVerticalDown,
          onVerticalDragStart: _onVerticalStart,
          onVerticalDragUpdate: _onVerticalUpdate,
          onVerticalDragEnd: (_) => _onVerticalEnd(),
          onVerticalDragCancel: _onVerticalEnd,
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.child,
              if (_dragging)
                Center(
                  child: IgnorePointer(
                    child: Container(
                      key: const Key('swipeSeekHud'),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xB8000000),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${formatDuration(_previewMs / 1000.0)} / ${formatDuration(widget.duration.inMilliseconds / 1000.0)}',
                            maxLines: 1,
                            softWrap: false,
                            style: AppTypography.tabular(
                              AppTypography.bodyMedium.copyWith(color: Colors.white),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            deltaText,
                            maxLines: 1,
                            softWrap: false,
                            style: AppTypography.tabular(
                              AppTypography.meta.copyWith(color: Colors.white70),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
