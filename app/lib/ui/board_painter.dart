// Draws the board: berries, pickups, the snake ribbon, particles and score pops.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../game/engine.dart';
import 'boss.dart';
import 'palette.dart';

class Particle {
  Particle(this.x, this.y, this.vx, this.vy, this.life, this.color);
  double x, y, vx, vy, life;
  final Color color;
}

class FloatText {
  FloatText(this.x, this.y, this.text, this.color);
  double x, y;
  double life = 0.9;
  final String text;
  final Color color;
}

class BoardPainter extends CustomPainter {
  BoardPainter({required this.engine, required this.particles, required this.floats, required this.shake, required this.clock});

  final Engine engine;
  final List<Particle> particles;
  final List<FloatText> floats;
  final double shake;
  final double clock;
  static final math.Random _jitter = math.Random();

  @override
  void paint(Canvas canvas, Size size) {
    final e = engine;
    final px = size.width, c = px / gridSize, t = e.progress;
    final frame = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14));

    canvas.save();
    if (shake > 0.01) {
      canvas.translate((_jitter.nextDouble() - 0.5) * shake * 10, (_jitter.nextDouble() - 0.5) * shake * 10);
    }
    canvas.clipRRect(frame);
    canvas.drawRRect(frame, Paint()..color = Palette.board);

    final dot = Paint()..color = Palette.cream.withValues(alpha: 0.07);
    for (var y = 0; y < gridSize; y++) {
      for (var x = 0; x < gridSize; x++) {
        canvas.drawRect(Rect.fromCenter(center: Offset((x + 0.5) * c, (y + 0.5) * c), width: 2, height: 2), dot);
      }
    }

    for (final b in e.blocks) {
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(b.x * c + 2, b.y * c + 2, c - 4, c - 4), const Radius.circular(5));
      canvas.drawRRect(r, Paint()..color = Palette.edge);
      canvas.drawRRect(
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = Palette.cream.withValues(alpha: 0.5));
    }

    // Boss fight: a marked square while a paper is in the air, then the paper itself.
    for (final q in e.papers) {
      if (!q.landed) {
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(q.cell.x * c + 2, q.cell.y * c + 2, c - 4, c - 4), const Radius.circular(4));
        final a = 0.65 + 0.35 * math.sin(clock * 20);
        canvas.drawRRect(r, Paint()..color = Palette.rasp.withValues(alpha: 0.22 * a));
        canvas.drawRRect(
            r,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = q.exam ? 3 : 2
              ..color = Palette.rasp.withValues(alpha: a));
        continue;
      }
      paintPaper(canvas, Offset((q.cell.x + 0.5) * c, (q.cell.y + 0.5) * c), c, q.rot, q.exam, alpha: q.ttl < 1.2 ? math.max(0.25, q.ttl / 1.2) : 1);
    }

    final food = e.food;
    if (food != null) {
      final o = Offset((food.x + 0.5) * c, (food.y + 0.5) * c);
      final pulse = math.sin(clock * 6) * 0.05;
      canvas.drawCircle(
          o,
          c * 0.55,
          Paint()
            ..color = Palette.mint.withValues(alpha: 0.35)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, c * 0.35));
      canvas.drawCircle(o, c * (0.3 + pulse), Paint()..color = Palette.mint);
      canvas.drawCircle(o - Offset(c * 0.09, c * 0.1), c * 0.07, Paint()..color = Colors.white.withValues(alpha: 0.7));
    }

    final bonus = e.bonus;
    if (bonus != null) {
      final o = Offset((bonus.cell.x + 0.5) * c, (bonus.cell.y + 0.5) * c);
      final star = Path();
      for (var i = 0; i < 10; i++) {
        final a = clock * 2 + i * math.pi / 5, r = c * (i.isOdd ? 0.17 : 0.38);
        final p = o + Offset(math.cos(a) * r, math.sin(a) * r);
        i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
      }
      star.close();
      canvas.drawPath(star, Paint()..color = Palette.saffron);
      _ring(canvas, o, c * 0.52, bonus.ttl / bonusSeconds, Palette.saffron);
    }

    final power = e.power;
    if (power != null) {
      final o = Offset((power.cell.x + 0.5) * c, (power.cell.y + 0.5) * c);
      final color = Palette.power(power.type!), g = c * 0.16;
      canvas.drawCircle(o, c * 0.38, Paint()..color = color);
      final ink = Paint()
        ..color = Palette.night
        ..strokeWidth = math.max(1.5, c * 0.08)
        ..strokeCap = StrokeCap.round;
      switch (power.type!) {
        case PowerType.ghost:
          canvas.drawCircle(o, g, ink..style = PaintingStyle.stroke);
        case PowerType.slow:
          canvas.drawPath(
              Path()
                ..moveTo(o.dx - g, o.dy - g)
                ..lineTo(o.dx + g, o.dy - g)
                ..lineTo(o.dx - g, o.dy + g)
                ..lineTo(o.dx + g, o.dy + g)
                ..close(),
              ink..style = PaintingStyle.fill);
        case PowerType.trim:
          canvas.drawLine(o - Offset(g, 0), o + Offset(g, 0), ink);
        case PowerType.doublePoints:
          _text(canvas, '×2', o, c * 0.36, Palette.night, FontWeight.w800);
      }
      _ring(canvas, o, c * 0.52, power.ttl / powerOnBoardSeconds, color);
    }

    if (!e.dead) _snake(canvas, c, t);

    for (final p in particles) {
      canvas.drawRect(
          Rect.fromCenter(center: Offset(p.x * c, p.y * c), width: 4, height: 4), Paint()..color = p.color.withValues(alpha: math.min(1, p.life * 2.5)));
    }
    for (final f in floats) {
      final o = Offset((f.x * c).clamp(c * 1.5, px - c * 1.5), math.max(c * 0.6, f.y * c));
      _text(canvas, f.text, o, c * 0.62, f.color.withValues(alpha: math.min(1, f.life * 2)), FontWeight.w900);
    }
    canvas.restore();

    // Edge: solid where it ends the run, faint where the board wraps.
    canvas.drawRRect(
        frame.deflate(1.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = e.wraps ? Palette.edge : Palette.saffron);
  }

  /// The snake is a ribbon of round-capped strokes, eased between cells.
  /// Where it wraps, each half is drawn off the edge and clipped.
  void _snake(Canvas canvas, double c, double t) {
    final e = engine, sn = e.snake, n = sn.length, ghost = e.active(PowerType.ghost);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = c * 0.72;
    var headAt = Offset((e.head.x + 0.5) * c, (e.head.y + 0.5) * c);
    var hd = Offset(e.dir.x.toDouble(), e.dir.y.toDouble());
    final tail = e.oldTail;

    for (var i = tail != null ? -1 : 0; i < n - 1; i++) {
      final a = i < 0 ? tail! : sn[i], b = sn[i + 1];
      var dx = b.x - a.x, dy = b.y - a.y;
      if (dx > 1) {
        dx = -1;
      } else if (dx < -1) {
        dx = 1;
      }
      if (dy > 1) {
        dy = -1;
      } else if (dy < -1) {
        dy = 1;
      }
      final wrapped = a.x + dx != b.x || a.y + dy != b.y;
      final s0 = i < 0 ? t : 0.0, e1 = i == n - 2 ? t : 1.0;
      final f = n > 1 ? (i + 1) / (n - 1) : 1.0;
      stroke.color = ghost ? Palette.lilac.withValues(alpha: 0.55) : Color.lerp(Palette.rasp, Palette.saffron, f)!;
      canvas.drawLine(Offset((a.x + dx * s0 + 0.5) * c, (a.y + dy * s0 + 0.5) * c), Offset((a.x + dx * e1 + 0.5) * c, (a.y + dy * e1 + 0.5) * c), stroke);
      if (wrapped) {
        canvas.drawLine(Offset((b.x - dx * (1 - s0) + 0.5) * c, (b.y - dy * (1 - s0) + 0.5) * c),
            Offset((b.x - dx * (1 - e1) + 0.5) * c, (b.y - dy * (1 - e1) + 0.5) * c), stroke);
      }
      if (i == n - 2) {
        headAt = Offset((b.x - dx * (1 - t) + 0.5) * c, (b.y - dy * (1 - t) + 0.5) * c);
        hd = Offset(dx.toDouble(), dy.toDouble());
      }
    }

    final side = Offset(-hd.dy, hd.dx);
    for (final s in [-1.0, 1.0]) {
      final eye = headAt + hd * (c * 0.1) + side * (s * c * 0.17);
      canvas.drawCircle(eye, c * 0.11, Paint()..color = Colors.white);
      canvas.drawCircle(eye + hd * (c * 0.04), c * 0.055, Paint()..color = Palette.night);
    }
  }

  void _ring(Canvas canvas, Offset o, double r, double fraction, Color color) {
    canvas.drawArc(
        Rect.fromCircle(center: o, radius: r),
        -math.pi / 2,
        math.pi * 2 * fraction.clamp(0, 1),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = color);
  }

  void _text(Canvas canvas, String text, Offset centre, double size, Color color, FontWeight weight) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: TextStyle(color: color, fontSize: size, fontWeight: weight, height: 1)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, centre - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant BoardPainter oldDelegate) => true;
}
