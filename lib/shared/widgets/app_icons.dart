import 'package:flutter/material.dart';

enum AppIconKind {
  download,
  globe,
  settings,
  plus,
  play,
  pause,
  retry,
  more,
  dragHandle,
  close,
  chevronDown,
  chevronUp,
  trash,
  check,
  back,
  fullscreen,
  fullscreenExit,
  share,
  externalOpen,
  volumeOn,
  volumeOff,
  ban,
  clock,
  network,
  lock,
  unlock,
  brightness,
  bookmark,
  info,
}

class AppIcon extends StatelessWidget {
  const AppIcon(
    this.kind, {
    super.key,
    this.size = 20,
    this.color,
    this.strokeWidth = 1.75,
  });

  final AppIconKind kind;
  final double size;
  final Color? color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final resolvedColor = color ?? IconTheme.of(context).color ?? Colors.black;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _AppIconPainter(
          kind: kind,
          color: resolvedColor,
          strokeWidth: strokeWidth,
        ),
      ),
    );
  }
}

class _AppIconPainter extends CustomPainter {
  _AppIconPainter({
    required this.kind,
    required this.color,
    required this.strokeWidth,
  });

  final AppIconKind kind;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    switch (kind) {
      case AppIconKind.download:
        canvas.drawLine(Offset(12 * s, 3 * s), Offset(12 * s, 15 * s), stroke);
        final arrow = Path()
          ..moveTo(7 * s, 11 * s)
          ..lineTo(12 * s, 16 * s)
          ..lineTo(17 * s, 11 * s);
        canvas.drawPath(arrow, stroke);
        canvas.drawLine(Offset(5 * s, 20 * s), Offset(19 * s, 20 * s), stroke);
      case AppIconKind.globe:
        canvas.drawCircle(Offset(12 * s, 12 * s), 9 * s, stroke);
        canvas.drawLine(Offset(3.6 * s, 9 * s), Offset(20.4 * s, 9 * s), stroke);
        canvas.drawLine(Offset(3.6 * s, 15 * s), Offset(20.4 * s, 15 * s), stroke);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(12 * s, 12 * s), width: 8 * s, height: 18 * s),
          stroke,
        );
      case AppIconKind.settings:
        canvas.drawCircle(Offset(12 * s, 12 * s), 3.2 * s, stroke);
        canvas.drawCircle(Offset(12 * s, 12 * s), 7.8 * s, stroke);
        for (final angle in [0, 45, 90, 135, 180, 225, 270, 315]) {
          final rad = angle * 3.14159265 / 180.0;
          final cosA = _cos(rad);
          final sinA = _sin(rad);
          canvas.drawLine(
            Offset((12 + 7.8 * cosA) * s, (12 + 7.8 * sinA) * s),
            Offset((12 + 10.2 * cosA) * s, (12 + 10.2 * sinA) * s),
            stroke,
          );
        }
      case AppIconKind.plus:
        canvas.drawLine(Offset(12 * s, 5 * s), Offset(12 * s, 19 * s), stroke);
        canvas.drawLine(Offset(5 * s, 12 * s), Offset(19 * s, 12 * s), stroke);
      case AppIconKind.play:
        final tri = Path()
          ..moveTo(7 * s, 5 * s)
          ..lineTo(19 * s, 12 * s)
          ..lineTo(7 * s, 19 * s)
          ..close();
        canvas.drawPath(tri, fill);
      case AppIconKind.pause:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(6 * s, 5 * s, 4 * s, 14 * s), Radius.circular(1 * s)),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(14 * s, 5 * s, 4 * s, 14 * s), Radius.circular(1 * s)),
          fill,
        );
      case AppIconKind.retry:
        final arc = Path()
          ..addArc(
            Rect.fromCircle(center: Offset(12 * s, 12 * s), radius: 7.5 * s),
            0.55,
            5.10,
          );
        canvas.drawPath(arc, stroke);
        final head = Path()
          ..moveTo(18.3 * s, 3.8 * s)
          ..lineTo(18.3 * s, 7.8 * s)
          ..lineTo(14.3 * s, 7.8 * s);
        canvas.drawPath(head, stroke);
      case AppIconKind.more:
        canvas.drawCircle(Offset(5.5 * s, 12 * s), 1.6 * s, fill);
        canvas.drawCircle(Offset(12 * s, 12 * s), 1.6 * s, fill);
        canvas.drawCircle(Offset(18.5 * s, 12 * s), 1.6 * s, fill);
      case AppIconKind.dragHandle:
        for (final y in [7.5, 12.0, 16.5]) {
          canvas.drawCircle(Offset(9 * s, y * s), 1.4 * s, fill);
          canvas.drawCircle(Offset(15 * s, y * s), 1.4 * s, fill);
        }
      case AppIconKind.close:
        canvas.drawLine(Offset(6 * s, 6 * s), Offset(18 * s, 18 * s), stroke);
        canvas.drawLine(Offset(18 * s, 6 * s), Offset(6 * s, 18 * s), stroke);
      case AppIconKind.chevronDown:
        final p = Path()
          ..moveTo(6 * s, 9 * s)
          ..lineTo(12 * s, 15 * s)
          ..lineTo(18 * s, 9 * s);
        canvas.drawPath(p, stroke);
      case AppIconKind.chevronUp:
        final p = Path()
          ..moveTo(6 * s, 15 * s)
          ..lineTo(12 * s, 9 * s)
          ..lineTo(18 * s, 15 * s);
        canvas.drawPath(p, stroke);
      case AppIconKind.trash:
        canvas.drawLine(Offset(4 * s, 7 * s), Offset(20 * s, 7 * s), stroke);
        canvas.drawLine(Offset(9 * s, 7 * s), Offset(10 * s, 4 * s), stroke);
        canvas.drawLine(Offset(10 * s, 4 * s), Offset(14 * s, 4 * s), stroke);
        canvas.drawLine(Offset(14 * s, 4 * s), Offset(15 * s, 7 * s), stroke);
        final body = Path()
          ..moveTo(6 * s, 7 * s)
          ..lineTo(7 * s, 20 * s)
          ..lineTo(17 * s, 20 * s)
          ..lineTo(18 * s, 7 * s);
        canvas.drawPath(body, stroke);
      case AppIconKind.check:
        final p = Path()
          ..moveTo(5 * s, 12.5 * s)
          ..lineTo(10 * s, 17 * s)
          ..lineTo(19 * s, 7 * s);
        canvas.drawPath(p, stroke);
      case AppIconKind.back:
        final p = Path()
          ..moveTo(14 * s, 5 * s)
          ..lineTo(7 * s, 12 * s)
          ..lineTo(14 * s, 19 * s);
        canvas.drawPath(p, stroke);
      case AppIconKind.fullscreen:
        final p = Path()
          ..moveTo(9 * s, 3 * s)
          ..lineTo(3 * s, 3 * s)
          ..lineTo(3 * s, 9 * s)
          ..moveTo(15 * s, 3 * s)
          ..lineTo(21 * s, 3 * s)
          ..lineTo(21 * s, 9 * s)
          ..moveTo(9 * s, 21 * s)
          ..lineTo(3 * s, 21 * s)
          ..lineTo(3 * s, 15 * s)
          ..moveTo(15 * s, 21 * s)
          ..lineTo(21 * s, 21 * s)
          ..lineTo(21 * s, 15 * s);
        canvas.drawPath(p, stroke);
      case AppIconKind.fullscreenExit:
        final p = Path()
          ..moveTo(3 * s, 9 * s)
          ..lineTo(9 * s, 9 * s)
          ..lineTo(9 * s, 3 * s)
          ..moveTo(21 * s, 9 * s)
          ..lineTo(15 * s, 9 * s)
          ..lineTo(15 * s, 3 * s)
          ..moveTo(3 * s, 15 * s)
          ..lineTo(9 * s, 15 * s)
          ..lineTo(9 * s, 21 * s)
          ..moveTo(21 * s, 15 * s)
          ..lineTo(15 * s, 15 * s)
          ..lineTo(15 * s, 21 * s);
        canvas.drawPath(p, stroke);
      case AppIconKind.share:
        // 标准三点连接分享图标：左中节点连接右上/右下节点，线条止于圆周外缘。
        canvas.drawCircle(Offset(6 * s, 12 * s), 2.3 * s, stroke);
        canvas.drawCircle(Offset(18 * s, 5.5 * s), 2.3 * s, stroke);
        canvas.drawCircle(Offset(18 * s, 18.5 * s), 2.3 * s, stroke);
        canvas.drawLine(Offset(8.1 * s, 10.9 * s), Offset(15.9 * s, 6.6 * s), stroke);
        canvas.drawLine(Offset(8.1 * s, 13.1 * s), Offset(15.9 * s, 17.4 * s), stroke);
      case AppIconKind.externalOpen:
        // 标准外部打开图标：缺右上角方框 + 指向右上角箭头。
        final box = Path()
          ..moveTo(11 * s, 6 * s)
          ..lineTo(5.5 * s, 6 * s)
          ..quadraticBezierTo(4 * s, 6 * s, 4 * s, 7.5 * s)
          ..lineTo(4 * s, 18.5 * s)
          ..quadraticBezierTo(4 * s, 20 * s, 5.5 * s, 20 * s)
          ..lineTo(16.5 * s, 20 * s)
          ..quadraticBezierTo(18 * s, 20 * s, 18 * s, 18.5 * s)
          ..lineTo(18 * s, 13 * s);
        canvas.drawPath(box, stroke);
        final arrow = Path()
          ..moveTo(14.5 * s, 4 * s)
          ..lineTo(20 * s, 4 * s)
          ..lineTo(20 * s, 9.5 * s);
        canvas.drawPath(arrow, stroke);
        canvas.drawLine(Offset(11 * s, 13 * s), Offset(20 * s, 4 * s), stroke);
      case AppIconKind.volumeOn:
        final speaker = Path()
          ..moveTo(3 * s, 9.5 * s)
          ..lineTo(7 * s, 9.5 * s)
          ..lineTo(11.5 * s, 5.5 * s)
          ..lineTo(11.5 * s, 18.5 * s)
          ..lineTo(7 * s, 14.5 * s)
          ..lineTo(3 * s, 14.5 * s)
          ..close();
        canvas.drawPath(speaker, stroke);
        final arcs = Path()
          ..addArc(Rect.fromCircle(center: Offset(11.5 * s, 12 * s), radius: 4.0 * s), -0.78, 1.56)
          ..addArc(Rect.fromCircle(center: Offset(11.5 * s, 12 * s), radius: 7.5 * s), -0.88, 1.76);
        canvas.drawPath(arcs, stroke);
      case AppIconKind.volumeOff:
        final speaker = Path()
          ..moveTo(3 * s, 9.5 * s)
          ..lineTo(7 * s, 9.5 * s)
          ..lineTo(11.5 * s, 5.5 * s)
          ..lineTo(11.5 * s, 18.5 * s)
          ..lineTo(7 * s, 14.5 * s)
          ..lineTo(3 * s, 14.5 * s)
          ..close();
        canvas.drawPath(speaker, stroke);
        canvas.drawLine(Offset(15.5 * s, 9.5 * s), Offset(20.5 * s, 14.5 * s), stroke);
        canvas.drawLine(Offset(20.5 * s, 9.5 * s), Offset(15.5 * s, 14.5 * s), stroke);
      case AppIconKind.ban:
        canvas.drawCircle(Offset(12 * s, 12 * s), 8.5 * s, stroke);
        canvas.drawLine(Offset(6.2 * s, 6.2 * s), Offset(17.8 * s, 17.8 * s), stroke);
      case AppIconKind.clock:
        canvas.drawCircle(Offset(12 * s, 12 * s), 8.5 * s, stroke);
        // 指针：12 点方向 40% 半径 + 4 点方向 55% 半径，与线性图标语言一致。
        canvas.drawLine(Offset(12 * s, 12 * s), Offset(12 * s, 7.4 * s), stroke);
        canvas.drawLine(Offset(12 * s, 12 * s), Offset(16.4 * s, 14.2 * s), stroke);
      case AppIconKind.network:
        final center = Offset(12 * s, 18.5 * s);
        canvas.drawCircle(center, 1.3 * s, fill);
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: 5.2 * s),
          -2.356,
          1.571,
          false,
          stroke,
        );
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: 9.2 * s),
          -2.356,
          1.571,
          false,
          stroke,
        );
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: 13.2 * s),
          -2.27,
          1.40,
          false,
          stroke,
        );
      case AppIconKind.lock:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(5 * s, 10 * s, 14 * s, 10 * s),
            Radius.circular(2 * s),
          ),
          stroke,
        );
        canvas.drawArc(
          Rect.fromCircle(center: Offset(12 * s, 10 * s), radius: 4 * s),
          3.14159,
          3.14159,
          false,
          stroke,
        );
        canvas.drawCircle(Offset(12 * s, 15 * s), 1.3 * s, fill);
      case AppIconKind.unlock:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(5 * s, 10 * s, 14 * s, 10 * s),
            Radius.circular(2 * s),
          ),
          stroke,
        );
        final shackle = Path()
          ..moveTo(8 * s, 10 * s)
          ..lineTo(8 * s, 7.5 * s)
          ..arcToPoint(
            Offset(16 * s, 7.5 * s),
            radius: Radius.circular(4 * s),
          );
        canvas.drawPath(shackle, stroke);
        canvas.drawCircle(Offset(12 * s, 15 * s), 1.3 * s, fill);
      case AppIconKind.brightness:
        canvas.drawCircle(Offset(12 * s, 12 * s), 4 * s, stroke);
        for (final angle in [0, 45, 90, 135, 180, 225, 270, 315]) {
          final rad = angle * 3.14159265 / 180.0;
          final cosA = _cos(rad);
          final sinA = _sin(rad);
          canvas.drawLine(
            Offset((12 + 7 * cosA) * s, (12 + 7 * sinA) * s),
            Offset((12 + 9.6 * cosA) * s, (12 + 9.6 * sinA) * s),
            stroke,
          );
        }
      case AppIconKind.bookmark:
        final bm = Path()
          ..moveTo(6.5 * s, 4.5 * s)
          ..lineTo(17.5 * s, 4.5 * s)
          ..lineTo(17.5 * s, 20.0 * s)
          ..lineTo(12.0 * s, 15.8 * s)
          ..lineTo(6.5 * s, 20.0 * s)
          ..close();
        canvas.drawPath(bm, stroke);
      case AppIconKind.info:
        canvas.drawCircle(Offset(12 * s, 12 * s), 9 * s, stroke);
        canvas.drawCircle(Offset(12 * s, 7.2 * s), 1 * s, fill);
        canvas.drawLine(Offset(12 * s, 11 * s), Offset(12 * s, 17 * s), stroke);
    }
  }

  double _cos(double r) {
    // Taylor series fallback not needed if dart:math imported, keep clean:
    return _cosTable(r);
  }

  double _sin(double r) {
    return _cosTable(r - 1.57079632679);
  }

  double _cosTable(double x) {
    // Normalize to [-pi, pi]
    const pi = 3.141592653589793;
    var a = x % (2 * pi);
    if (a > pi) a -= 2 * pi;
    if (a < -pi) a += 2 * pi;
    final a2 = a * a;
    return 1 - a2 / 2 + (a2 * a2) / 24 - (a2 * a2 * a2) / 720;
  }

  @override
  bool shouldRepaint(covariant _AppIconPainter oldDelegate) {
    return oldDelegate.kind != kind ||
        oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
