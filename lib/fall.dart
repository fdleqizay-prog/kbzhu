// Падающие частицы на фоне: снег, листья, лепестки сакуры.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'look.dart';

class _P {
  double x = 0, y = 0, vy = 0, drift = 0, sway = 0, phase = 0, rot = 0, vr = 0, size = 0;
  Color color = Colors.white;
}

class FallLayer extends StatefulWidget {
  /// 1 — снег, 2 — листья, 3 — сакура.
  final int kind;
  const FallLayer({super.key, required this.kind});
  @override
  State<FallLayer> createState() => _FallState();
}

class _FallState extends State<FallLayer> with SingleTickerProviderStateMixin {
  final rnd = math.Random();
  final ps = <_P>[];
  final tick = ValueNotifier<int>(0);
  late final Ticker ticker;
  Duration last = Duration.zero;
  Size size = Size.zero;

  static const leaves = [Color(0xFFE8833A), Color(0xFFD9532B), Color(0xFFF2B33D), Color(0xFFB5462A)];
  static const petals = [Color(0xFFFFC1D9), Color(0xFFFFB0CC), Color(0xFFFFD6E6), Color(0xFFF7A8C4)];

  @override
  void initState() {
    super.initState();
    ticker = createTicker(_step)..start();
  }

  @override
  void dispose() {
    ticker.dispose();
    tick.dispose();
    super.dispose();
  }

  void _spawn(_P p, {bool anywhere = false}) {
    final k = widget.kind;
    p.size = k == 1 ? 1.5 + rnd.nextDouble() * 2.5 : 6 + rnd.nextDouble() * 6;
    p.x = rnd.nextDouble() * size.width;
    p.y = anywhere ? rnd.nextDouble() * size.height : -20 - rnd.nextDouble() * 40;
    p.vy = k == 1 ? 25 + rnd.nextDouble() * 35 : 30 + rnd.nextDouble() * 30;
    p.drift = k == 1 ? 10 + rnd.nextDouble() * 15 : 25 + rnd.nextDouble() * 30;
    p.sway = .5 + rnd.nextDouble();
    p.phase = rnd.nextDouble() * math.pi * 2;
    p.rot = rnd.nextDouble() * math.pi * 2;
    p.vr = (rnd.nextDouble() - .5) * 2.5;
    p.color = k == 1
        ? (skin.dark ? Colors.white : const Color(0xFF9FB0C8)).withAlpha(120 + rnd.nextInt(110))
        : (k == 2 ? leaves : petals)[rnd.nextInt(4)].withAlpha(200 + rnd.nextInt(55));
  }

  void _step(Duration d) {
    final dt = (d - last).inMicroseconds / 1e6;
    last = d;
    if (dt <= 0 || dt > .1 || size.isEmpty) return;
    final t = d.inMilliseconds / 1000;
    for (final p in ps) {
      p.y += p.vy * dt;
      p.x += math.sin(p.phase + t * p.sway) * p.drift * dt;
      p.rot += p.vr * dt;
      if (p.y > size.height + 20 || p.x < -30 || p.x > size.width + 30) _spawn(p);
    }
    tick.value++;
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: LayoutBuilder(builder: (c, box) {
            final s = Size(box.maxWidth, box.maxHeight);
            if (s != size) {
              size = s;
              final n = (s.width * s.height / 9000).clamp(15, 60).round();
              ps.clear();
              for (var i = 0; i < n; i++) {
                final p = _P();
                _spawn(p, anywhere: true);
                ps.add(p);
              }
            }
            return CustomPaint(size: s, painter: _Painter(ps, widget.kind, tick));
          }),
        ),
      );
}

class _Painter extends CustomPainter {
  final List<_P> ps;
  final int kind;
  _Painter(this.ps, this.kind, Listenable repaint) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = true;
    for (final p in ps) {
      paint.color = p.color;
      if (kind == 1) {
        canvas.drawCircle(Offset(p.x, p.y), p.size, paint);
        continue;
      }
      canvas.save();
      canvas.translate(p.x, p.y);
      canvas.rotate(p.rot);
      final s = p.size;
      final path = Path();
      if (kind == 2) {
        // лист: заострённый овал с прожилкой
        path.moveTo(0, -s);
        path.quadraticBezierTo(s * .9, 0, 0, s);
        path.quadraticBezierTo(-s * .9, 0, 0, -s);
        canvas.drawPath(path, paint);
        canvas.drawLine(Offset(0, -s), Offset(0, s), Paint()
          ..color = const Color(0x55000000)
          ..strokeWidth = .8);
      } else {
        // лепесток сакуры с вырезом на конце
        path.moveTo(0, s);
        path.quadraticBezierTo(s * .9, s * .1, s * .35, -s * .8);
        path.lineTo(0, -s * .5);
        path.lineTo(-s * .35, -s * .8);
        path.quadraticBezierTo(-s * .9, s * .1, 0, s);
        canvas.drawPath(path, paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Painter old) => true;
}
