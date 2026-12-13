// The live board: owns the frame ticker, runs the engine and turns its events into effects.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../game/ai.dart';
import '../game/engine.dart';
import 'board_painter.dart';
import 'palette.dart';

class GameBoard extends StatefulWidget {
  const GameBoard({super.key, required this.engine, this.paused = false, this.onFrame});

  final Engine engine;
  final bool paused;

  /// Called after every frame so the screen around the board can refresh its numbers.
  final VoidCallback? onFrame;

  @override
  State<GameBoard> createState() => _GameBoardState();
}

class _GameBoardState extends State<GameBoard> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  final List<Particle> _particles = [];
  final List<FloatText> _floats = [];
  final math.Random _rng = math.Random();
  double _shake = 0;
  double _clock = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void didUpdateWidget(GameBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.engine, widget.engine)) {
      _particles.clear();
      _floats.clear();
      _shake = 0;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _onTick(Duration now) {
    final dt = math.min((now - _last).inMicroseconds / 1e6, 0.1);
    _last = now;
    final e = widget.engine;
    if (!widget.paused) {
      _clock += dt;
      e.update(dt, pilot: e.ai ? chooseAiMove : null);
      for (final ev in e.events) {
        _react(ev);
      }
      e.events.clear();
      for (final p in _particles) {
        p.x += p.vx * dt;
        p.y += p.vy * dt;
        p.vx *= 0.94;
        p.vy *= 0.94;
        p.life -= dt;
      }
      _particles.removeWhere((p) => p.life <= 0);
      for (final f in _floats) {
        f.y -= dt * 1.4;
        f.life -= dt;
      }
      _floats.removeWhere((f) => f.life <= 0);
      _shake *= math.exp(-dt * 7);
    }
    widget.onFrame?.call();
    if (mounted) setState(() {});
  }

  void _react(GameEvent ev) {
    final player = !widget.engine.ai;
    switch (ev.kind) {
      case EventKind.eat:
        _burst(ev.cell, Palette.mint, 10, 5);
        _floats.add(FloatText(ev.cell.x + 0.5, ev.cell.y.toDouble(), ev.text, Palette.mint));
        if (player) HapticFeedback.selectionClick();
      case EventKind.bonus:
        _burst(ev.cell, Palette.saffron, 18, 7);
        _floats.add(FloatText(ev.cell.x + 0.5, ev.cell.y.toDouble(), ev.text, Palette.saffron));
        if (player) HapticFeedback.mediumImpact();
      case EventKind.power:
        final color = Palette.power(ev.power!);
        _burst(ev.cell, color, 14, 6);
        _floats.add(FloatText(ev.cell.x + 0.5, ev.cell.y.toDouble(), ev.text, color));
        if (player) HapticFeedback.mediumImpact();
      case EventKind.block:
        _burst(ev.cell, Palette.cream, 8, 3);
      case EventKind.paper:
        _burst(ev.cell, Palette.cream, 6, 3);
      case EventKind.die:
        _shake = 1;
        final sn = widget.engine.snake;
        for (var i = 0; i < sn.length; i++) {
          _burst(sn[i], i.isOdd ? Palette.rasp : Palette.saffron, 3, 6);
        }
        if (player) HapticFeedback.heavyImpact();
    }
  }

  void _burst(Cell cell, Color color, int count, double speed) {
    for (var i = 0; i < count; i++) {
      final a = _rng.nextDouble() * math.pi * 2, v = (0.4 + _rng.nextDouble()) * speed;
      _particles.add(Particle(cell.x + 0.5, cell.y + 0.5, math.cos(a) * v, math.sin(a) * v, 0.5 + _rng.nextDouble() * 0.4, color));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: CustomPaint(
        painter: BoardPainter(engine: widget.engine, particles: _particles, floats: _floats, shake: _shake, clock: _clock),
      ),
    );
  }
}
