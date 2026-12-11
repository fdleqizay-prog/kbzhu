// Рисунки фона для нестандартных тем.
import 'dart:math' as math;

import 'package:flutter/material.dart';

class PatternPainter extends CustomPainter {
  final String kind;
  const PatternPainter(this.kind);

  @override
  void paint(Canvas c, Size s) {
    final p = Paint()..isAntiAlias = true;
    final rnd = math.Random(11);
    switch (kind) {
      case 'chalk': // разводы мела и деревянная рамка
        for (var i = 0; i < 6; i++) {
          p.shader = RadialGradient(colors: [const Color(0x14FFFFFF), const Color(0x00FFFFFF)])
              .createShader(Rect.fromCircle(center: Offset(rnd.nextDouble() * s.width, rnd.nextDouble() * s.height), radius: 160));
          c.drawRect(Offset.zero & s, p);
        }
        p.shader = null;
        p
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..color = const Color(0xFF7A4A24);
        c.drawRect((Offset.zero & s).deflate(7), p);
        p
          ..strokeWidth = 2
          ..color = const Color(0x55000000);
        c.drawRect((Offset.zero & s).deflate(14), p);
      case 'grid': // тетрадная клетка и красное поле
        p.color = const Color(0xFFC9DCEF);
        for (double x = 0; x < s.width; x += 20) {
          c.drawLine(Offset(x, 0), Offset(x, s.height), p);
        }
        for (double y = 0; y < s.height; y += 20) {
          c.drawLine(Offset(0, y), Offset(s.width, y), p);
        }
        p
          ..color = const Color(0xFFE8575A)
          ..strokeWidth = 2;
        c.drawLine(const Offset(30, 0), Offset(30, s.height), p);
      case 'cork': // пробковая доска
        for (var i = 0; i < (s.width * s.height / 90).clamp(200, 9000); i++) {
          p.color = rnd.nextBool() ? const Color(0x22000000) : const Color(0x22FFFFFF);
          c.drawCircle(Offset(rnd.nextDouble() * s.width, rnd.nextDouble() * s.height), 0.8 + rnd.nextDouble() * 1.4, p);
        }
        p
          ..style = PaintingStyle.stroke
          ..strokeWidth = 12
          ..color = const Color(0xFF6D4423);
        c.drawRect((Offset.zero & s).deflate(6), p);
      case 'carbon': // карбон
        p.color = const Color(0x0DFFFFFF);
        for (double x = -s.height; x < s.width; x += 8) {
          c.drawLine(Offset(x, 0), Offset(x + s.height, s.height), p..strokeWidth = 3);
        }
      case 'stripes70': // полосы сверху
        const cols = [Color(0xFFE8763A), Color(0xFFF4B942), Color(0xFFC6D36B), Color(0xFF8A5A2B)];
        for (var i = 0; i < 4; i++) {
          p.color = cols[i];
          c.drawRect(Rect.fromLTWH(0, i * 14.0, s.width, 14), p);
        }
      case 'watercolor': // акварельные пятна
        const cols = [Color(0x449FD0F5), Color(0x44FFC49A), Color(0x44B8E6A8), Color(0x44D6BDF5)];
        for (var i = 0; i < 8; i++) {
          final o = Offset(rnd.nextDouble() * s.width, rnd.nextDouble() * s.height);
          p.shader = RadialGradient(colors: [cols[i % 4], cols[i % 4].withAlpha(0)])
              .createShader(Rect.fromCircle(center: o, radius: 120 + rnd.nextDouble() * 80));
          c.drawCircle(o, 200, p);
        }
      case 'kraft': // волокна крафт-бумаги
        p.strokeWidth = 1;
        for (var i = 0; i < (s.width * s.height / 600).clamp(100, 3000); i++) {
          final x = rnd.nextDouble() * s.width, y = rnd.nextDouble() * s.height;
          p.color = rnd.nextBool() ? const Color(0x14000000) : const Color(0x12FFFFFF);
          c.drawLine(Offset(x, y), Offset(x + 6 + rnd.nextDouble() * 10, y + rnd.nextDouble() * 3), p);
        }
      case 'scanlines': // строки развёртки
        p.color = const Color(0x0AFFFFFF);
        for (double y = 0; y < s.height; y += 3) {
          c.drawRect(Rect.fromLTWH(0, y, s.width, 1), p);
        }
      case 'stars': // звёзды
        for (var i = 0; i < (s.width * s.height / 2500).clamp(60, 600); i++) {
          p.color = Colors.white.withAlpha(90 + rnd.nextInt(165));
          c.drawCircle(Offset(rnd.nextDouble() * s.width, rnd.nextDouble() * s.height), .5 + rnd.nextDouble() * 1.2, p);
        }
      case 'wood': // доски
        for (double x = 0; x < s.width; x += 40) {
          p.color = (x ~/ 40).isEven ? const Color(0x00000000) : const Color(0x18000000);
          c.drawRect(Rect.fromLTWH(x, 0, 40, s.height), p);
        }
      case 'blueprint': // сетка чертежа
        for (double x = 0; x < s.width; x += 12) {
          p.color = (x % 60 == 0) ? const Color(0x1FFFFFFF) : const Color(0x0DFFFFFF);
          c.drawLine(Offset(x, 0), Offset(x, s.height), p);
        }
        for (double y = 0; y < s.height; y += 12) {
          p.color = (y % 60 == 0) ? const Color(0x1FFFFFFF) : const Color(0x0DFFFFFF);
          c.drawLine(Offset(0, y), Offset(s.width, y), p);
        }
      case 'brick': // кирпичная стена
        p.color = const Color(0xFF3A1C16);
        for (double y = 0; y < s.height; y += 26) {
          c.drawRect(Rect.fromLTWH(0, y, s.width, 2), p);
          final shift = ((y ~/ 26).isEven) ? 0.0 : 26.0;
          for (double x = -shift; x < s.width; x += 52) {
            c.drawRect(Rect.fromLTWH(x, y, 2, 26), p);
          }
        }
        p.shader = const RadialGradient(center: Alignment(0, -.7), radius: .8, colors: [Color(0x40FF4FA3), Color(0x00FF4FA3)])
            .createShader(Offset.zero & s);
        c.drawRect(Offset.zero & s, p);
    }
  }

  @override
  bool shouldRepaint(PatternPainter old) => old.kind != kind;
}
