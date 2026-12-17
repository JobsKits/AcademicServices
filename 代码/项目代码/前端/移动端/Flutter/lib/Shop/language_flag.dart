import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 离线 CanvasKit 无法依赖系统 Emoji 字体渲染区域指示符。
class ShopLanguageFlag extends CustomPainter {
  const ShopLanguageFlag(this.language);
  final String language;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint();
    const white = Colors.white,
        red = Color(0xffd52b36),
        blue = Color(0xff21468b);
    void rect(double x, double y, double w, double h, Color color) =>
        canvas.drawRect(Rect.fromLTWH(x, y, w, h), ink..color = color);
    void star(double x, double y, double r, double angle) {
      final path = Path();
      for (var i = 0; i < 5; i++) {
        final a = angle + i * 4 * math.pi / 5;
        final dx = x + r * math.cos(a), dy = y + r * math.sin(a);
        if (i == 0) {
          path.moveTo(dx, dy);
        } else {
          path.lineTo(dx, dy);
        }
      }
      canvas.drawPath(path..close(), ink..color = const Color(0xffffde00));
    }

    canvas.save();
    canvas.scale(size.width / 30, size.height / 20);
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 30, 20),
        const Radius.circular(1.5),
      ),
    );
    rect(0, 0, 30, 20, white);
    switch (language) {
      case 'fr':
        rect(0, 0, 10, 20, blue);
        rect(20, 0, 10, 20, red);
      case 'de':
        rect(0, 0, 30, 7, Colors.black);
        rect(0, 7, 30, 6, red);
        rect(0, 13, 30, 7, const Color(0xffffce00));
      case 'es':
        rect(0, 0, 30, 20, red);
        rect(0, 5, 30, 10, const Color(0xffffc400));
        rect(7, 8, 3, 4, red);
      case 'ru':
        rect(0, 7, 30, 6, blue);
        rect(0, 13, 30, 7, red);
      case 'ja':
        canvas.drawCircle(const Offset(15, 10), 6, ink..color = red);
      case 'en':
        for (var i = 0; i < 13; i += 2) {
          rect(0, i * 20 / 13, 30, 20 / 13, red);
        }
        rect(0, 0, 13, 140 / 13, blue);
        for (var i = 0; i < 9; i++) {
          for (var j = 0; j < 6 - i % 2; j++) {
            canvas.drawCircle(
              Offset(1.0 + 2.2 * j + 1.1 * (i % 2), 1.0 + i * 1.1),
              0.42,
              ink..color = white,
            );
          }
        }
      case 'ko':
        canvas.translate(15, 10);
        canvas.rotate(math.atan2(2, 3));
        canvas.drawCircle(Offset.zero, 5, ink..color = blue);
        canvas.drawArc(
          const Rect.fromLTWH(-5, -5, 10, 10),
          math.pi,
          math.pi,
          true,
          ink..color = red,
        );
        canvas.drawCircle(const Offset(-2.5, 0), 2.5, ink..color = red);
        canvas.drawCircle(const Offset(2.5, 0), 2.5, ink..color = blue);
        for (final pattern in [7, 0, 2, 5]) {
          for (var i = 0; i < 3; i++) {
            rect(7.5 + i * 1.5, -3.5, 1, 7, Colors.black);
            if (pattern & (1 << i) != 0) {
              rect(7.5 + i * 1.5, -0.4, 1, 0.8, white);
            }
          }
          canvas.rotate(
            pattern == 7 || pattern == 2
                ? -math.pi
                : math.pi - 2 * math.atan2(2, 3),
          );
        }
      default:
        rect(0, 0, 30, 20, const Color(0xffde2910));
        star(5, 5, 3, -math.pi / 2);
        for (final point in const [
          Offset(10, 2),
          Offset(12, 4),
          Offset(12, 7),
          Offset(10, 9),
        ]) {
          star(point.dx, point.dy, 1, math.atan2(5 - point.dy, 5 - point.dx));
        }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ShopLanguageFlag oldDelegate) =>
      language != oldDelegate.language;
}
