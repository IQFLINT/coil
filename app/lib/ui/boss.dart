// The boss fight's pictures: the teacher above the board and the papers he throws.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../game/engine.dart';
import '../live/protocol.dart';
import 'palette.dart';

const String bossIdle = 'assets/boss/idle.webp';
const String bossAttack = 'assets/boss/attack.webp';
const String bossTaunt = 'assets/boss/taunt.webp';
const String bossTitle = 'assets/boss/title.jpg';

/// The picture for what he is doing: '' walking, 'q' throwing a quiz, 'e' holding up a final exam.
String bossPose(String kind) => kind == 'e' ? bossTaunt : (kind == 'q' ? bossAttack : bossIdle);

/// What he shouts while he throws.
String bossShout(String kind) => kind == 'e' ? 'Final exam!' : 'Pop quiz!';

const Color _quizInk = Color(0xFF2F7FB8);

/// One sheet of paper, [c] being the size of a board square. A quiz has a blue question mark,
/// a final exam is a little bigger with a red F and a red edge.
void paintPaper(Canvas canvas, Offset centre, double c, double rot, bool exam, {double alpha = 1, double scale = 1, bool shadow = false}) {
  final w = c * (exam ? 0.8 : 0.66), h = c * (exam ? 0.96 : 0.84);
  final sheet = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w, height: h), const Radius.circular(2));
  canvas.save();
  canvas.translate(centre.dx, centre.dy);
  canvas.rotate(rot);
  canvas.scale(scale);
  if (shadow) canvas.drawRRect(sheet.shift(const Offset(0, 2)), Paint()..color = Colors.black.withValues(alpha: 0.4 * alpha));
  canvas.drawRRect(sheet, Paint()..color = Palette.cream.withValues(alpha: alpha));
  if (exam) {
    canvas.drawRRect(
        sheet,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Palette.rasp.withValues(alpha: alpha));
  }
  final line = Paint()..color = Palette.night.withValues(alpha: 0.35 * alpha);
  canvas.drawRect(Rect.fromLTWH(-w * 0.33, h * 0.1, w * 0.66, 1.5), line);
  canvas.drawRect(Rect.fromLTWH(-w * 0.33, h * 0.27, w * 0.42, 1.5), line);
  final mark = TextPainter(
    text: TextSpan(
        text: exam ? 'F' : '?',
        style: TextStyle(color: (exam ? Palette.rasp : _quizInk).withValues(alpha: alpha), fontSize: c * 0.4, fontWeight: FontWeight.w800, height: 1)),
    textDirection: TextDirection.ltr,
  )..layout();
  mark.paint(canvas, Offset(-mark.width / 2, -h * 0.2 - mark.height / 2));
  canvas.restore();
}

/// The board with the teacher standing above it. He is outside the game: he walks along the top
/// edge, and his papers fly from his hand over the edge onto their squares.
class TeacherStage extends StatelessWidget {
  const TeacherStage({super.key, required this.engine, required this.board, required this.side, required this.room, required this.at, required this.kind});

  final Engine engine;
  final Widget board;

  /// The width and height of the board.
  final double side;

  /// The height kept above the board for the teacher.
  final double room;

  /// Where he stands along the top edge, in pixels from the left.
  final double at;

  /// '' while he walks, 'q' while he throws a quiz, 'e' for a final exam.
  final String kind;

  /// Where a paper leaves his hand, as a fraction of the board's width.
  static double hand(double at, double room, double side, bool exam) => side <= 0 ? 0.5 : (at + room * (exam ? -0.3 : 0.3)) / side;

  @override
  Widget build(BuildContext context) {
    final onRight = at > side / 2, throwing = kind.isNotEmpty, exam = kind == 'e';
    return SizedBox(
      width: side,
      height: room + side,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: 0, top: room, width: side, height: side, child: board),
          // His name sits on the side he is not standing on.
          Positioned(
            top: 0,
            left: onRight ? 4 : null,
            right: onRight ? null : 4,
            child: Text(bossName.toUpperCase(),
                style: const TextStyle(color: Palette.rasp, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.8, height: 1)),
          ),
          Positioned(
            left: at - room,
            top: 2,
            width: room * 2,
            height: room,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Image.asset(bossPose(kind),
                  key: const ValueKey('teacher'), height: room, fit: BoxFit.fitHeight, gaplessPlayback: true, filterQuality: FilterQuality.medium, semanticLabel: 'The teacher'),
            ),
          ),
          Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _FlightPainter(engine, room, side)))),
          // What he shouts stays readable: it sits on top of the flying papers.
          if (throwing)
            Positioned(
              bottom: side + room * 0.4,
              left: onRight ? null : at + room * 0.48,
              right: onRight ? side - at + room * 0.48 : null,
              child: Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  decoration: BoxDecoration(color: exam ? Palette.rasp : Palette.cream, borderRadius: BorderRadius.circular(10)),
                  child: Text(bossShout(kind),
                      style: TextStyle(color: exam ? Palette.cream : Palette.night, fontSize: 16, fontWeight: FontWeight.w900, height: 1)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Papers on their way: from his hand, up and over the edge, down onto their squares.
class _FlightPainter extends CustomPainter {
  _FlightPainter(this.engine, this.room, this.side);

  final Engine engine;
  final double room, side;

  @override
  void paint(Canvas canvas, Size size) {
    final c = side / gridSize;
    for (final q in engine.papers) {
      if (q.landed || q.flight <= 0) continue;
      final p = (1 - q.warn / q.flight).clamp(0.0, 1.0), t = math.pow(p, 1.25).toDouble();
      final a = Offset(q.from * side, room * 0.28);
      final b = Offset((q.cell.x + 0.5) * c, room + (q.cell.y + 0.5) * c);
      final over = Offset(a.dx + (b.dx - a.dx) * 0.3, a.dy - math.min(70, room * 0.8));
      final at = a * ((1 - t) * (1 - t)) + over * (2 * (1 - t) * t) + b * (t * t);
      paintPaper(canvas, at, c, q.rot - (1 - t) * 4.4, q.exam, scale: 0.5 + 0.5 * math.min(1, t * 3), shadow: true);
    }
  }

  @override
  bool shouldRepaint(covariant _FlightPainter oldDelegate) => true;
}
