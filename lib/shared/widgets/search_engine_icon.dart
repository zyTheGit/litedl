import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:litedl/core/models/search_engine.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:litedl/shared/widgets/app_icons.dart';

/// 搜索引擎品牌/默认图标：内置引擎使用对应品牌色标；自定义引擎优先展示用户上传的
/// 本地图片，未上传或文件不可用时以默认 globe 图标兜底。
class SearchEngineIcon extends StatelessWidget {
  const SearchEngineIcon({super.key, required this.config, this.size = 18});

  final SearchEngineConfig config;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (config.mode == SearchEngineMode.custom) {
      final path = config.customIconPath.trim();
      if (path.isNotEmpty && File(path).existsSync()) {
        return SizedBox(
          width: size,
          height: size,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(size * 0.22),
            child: Image.file(
              File(path),
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => _fallbackIcon(context),
            ),
          ),
        );
      }
      return SizedBox(width: size, height: size, child: _fallbackIcon(context));
    }
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _BrandEnginePainter(config.mode)),
    );
  }

  Widget _fallbackIcon(BuildContext context) {
    return AppIcon(
      AppIconKind.globe,
      size: size,
      color: context.appColors.textPrimary,
    );
  }
}

class _BrandEnginePainter extends CustomPainter {
  _BrandEnginePainter(this.mode);

  final SearchEngineMode mode;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    switch (mode) {
      case SearchEngineMode.google:
        _paintGoogle(canvas, s);
      case SearchEngineMode.duckduckgo:
        _paintDuckDuckGo(canvas, s);
      case SearchEngineMode.startpage:
        _paintStartpage(canvas, s);
      case SearchEngineMode.bing:
        _paintBing(canvas, s);
      case SearchEngineMode.custom:
        break;
    }
  }

  void _paintGoogle(Canvas canvas, double s) {
    final rect = Rect.fromCircle(
      center: Offset(12 * s, 12 * s),
      radius: 7.3 * s,
    );
    const start = math.pi / 180;
    Paint arc(int color) => Paint()
      ..color = Color(color)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2 * s
      ..strokeCap = StrokeCap.butt;
    canvas.drawArc(rect, 205 * start, 80 * start, false, arc(0xFFEA4335));
    canvas.drawArc(rect, 130 * start, 68 * start, false, arc(0xFFFBBC05));
    canvas.drawArc(rect, 45 * start, 78 * start, false, arc(0xFF34A853));
    canvas.drawArc(rect, -55 * start, 92 * start, false, arc(0xFF4285F4));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(11.6 * s, 9.8 * s, 8.6 * s, 4.4 * s),
        Radius.circular(1.0 * s),
      ),
      Paint()..color = const Color(0xFF4285F4),
    );
  }

  void _paintDuckDuckGo(Canvas canvas, double s) {
    canvas.drawCircle(
      Offset(12 * s, 12 * s),
      9.4 * s,
      Paint()..color = const Color(0xFFDE5833),
    );
    canvas.drawCircle(
      Offset(10.6 * s, 10.8 * s),
      4.5 * s,
      Paint()..color = Colors.white,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(15.4 * s, 12.2 * s),
        width: 5.4 * s,
        height: 2.7 * s,
      ),
      Paint()..color = const Color(0xFFF4B63F),
    );
    canvas.drawCircle(
      Offset(12.0 * s, 9.9 * s),
      0.9 * s,
      Paint()..color = const Color(0xFF2B1B12),
    );
  }

  void _paintStartpage(Canvas canvas, double s) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(2.5 * s, 2.5 * s, 19 * s, 19 * s),
        Radius.circular(5 * s),
      ),
      Paint()..color = const Color(0xFF5B6CF9),
    );
    final path = Path()
      ..moveTo(15.8 * s, 8.2 * s)
      ..cubicTo(15.4 * s, 6.0 * s, 8.8 * s, 5.8 * s, 8.8 * s, 9.0 * s)
      ..cubicTo(8.8 * s, 12.4 * s, 15.4 * s, 11.2 * s, 15.4 * s, 14.8 * s)
      ..cubicTo(15.4 * s, 18.0 * s, 8.8 * s, 17.8 * s, 8.4 * s, 15.2 * s);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _paintBing(Canvas canvas, double s) {
    final paint = Paint()
      ..color = const Color(0xFF008373)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.6 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(Offset(8.8 * s, 4.8 * s), Offset(8.8 * s, 17.6 * s), paint);
    final bowl = Path()
      ..moveTo(8.8 * s, 12.0 * s)
      ..cubicTo(13.2 * s, 8.6 * s, 19.2 * s, 10.6 * s, 18.4 * s, 14.8 * s)
      ..cubicTo(17.8 * s, 18.2 * s, 12.4 * s, 18.8 * s, 8.8 * s, 17.2 * s);
    canvas.drawPath(bowl, paint);
  }

  @override
  bool shouldRepaint(covariant _BrandEnginePainter oldDelegate) =>
      oldDelegate.mode != mode;
}
