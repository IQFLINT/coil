// Coil game rules. Pure Dart with no Flutter imports, so it can be unit tested.
import 'dart:math' as math;

const int gridSize = 20;

enum GameMode { walls, wrap, gauntlet, classChallenge }

enum PowerType { ghost, slow, trim, doublePoints }

enum EventKind { eat, bonus, power, block, die, paper }

class Cell {
  final int x, y;
  const Cell(this.x, this.y);

  @override
  bool operator ==(Object other) => other is Cell && other.x == x && other.y == y;

  @override
  int get hashCode => y * 64 + x;

  @override
  String toString() => '($x, $y)';
}

/// A bonus star or a power-up lying on the board, with the seconds it has left.
class Pickup {
  Pickup(this.cell, this.ttl, [this.type]);
  final Cell cell;
  double ttl;
  final PowerType? type;
}

/// A paper the teacher threw in a boss fight. It is in the air while [warn] counts down,
/// then lies on its square and blocks the way until [ttl] runs out.
class Paper {
  Paper(this.cell, this.warn, this.ttl, this.rot, this.exam, this.from) : flight = warn;
  final Cell cell;
  double warn;
  double ttl;

  /// How far it is turned once it lies on the board, in radians.
  final double rot;

  /// True for a final exam, false for a quiz.
  final bool exam;

  /// Where along the top edge it was thrown from, 0 (left) to 1 (right).
  final double from;

  /// Seconds the whole throw takes.
  final double flight;

  bool get landed => warn <= 0;
}

/// Something the screen should react to: a score pop, a burst, a buzz.
class GameEvent {
  const GameEvent(this.kind, this.cell, {this.text = '', this.power});
  final EventKind kind;
  final Cell cell;
  final String text;
  final PowerType? power;
}

const Map<PowerType, String> powerLabels = {
  PowerType.ghost: 'Ghost',
  PowerType.slow: 'Slow',
  PowerType.trim: 'Trim',
  PowerType.doublePoints: 'Double',
};

const Map<PowerType, double> powerSeconds = {
  PowerType.ghost: 6,
  PowerType.slow: 6,
  PowerType.trim: 0,
  PowerType.doublePoints: 8,
};

const double bonusSeconds = 6.5;
const double powerOnBoardSeconds = 9;
const double classRoundSeconds = 120;
const double quizPaperSeconds = 7;
const double examPaperSeconds = 8;

// ---- helpers shared with the web version, so codes and boards match ----

/// 32-bit multiply that gives the same answer on phones and on the web.
int imul32(int a, int b) {
  final ah = (a >>> 16) & 0xffff, al = a & 0xffff;
  final bh = (b >>> 16) & 0xffff, bl = b & 0xffff;
  return (al * bl + (((ah * bl + al * bh) & 0xffff) << 16)) & 0xffffffff;
}

int fnv1a(String text) {
  var h = 2166136261;
  for (final unit in text.codeUnits) {
    h = imul32(h ^ unit, 16777619);
  }
  return h;
}

String cleanName(String name) {
  final n = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  return n.length > 16 ? n.substring(0, 16) : n;
}

String cleanCode(String code) => code.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// Letters and digits used in codes. Look-alikes such as O and 0, I and 1 are left out.
const String codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/// The three characters a player reads out with their score.
/// The host board recomputes them, so a made-up score does not match.
String checkCode(String code, String name, int score) {
  final h = fnv1a('${cleanCode(code)}|${cleanName(name).toLowerCase()}|$score|coil');
  return codeAlphabet[h % 32] + codeAlphabet[(h >>> 5) % 32] + codeAlphabet[(h >>> 10) % 32];
}

int classSeed(String code) => fnv1a('coil-class-${cleanCode(code)}');

class Engine {
  Engine({
    required this.mode,
    this.ai = false,
    int? seed,
    this.name = '',
    this.code = '',
    math.Random? random,
  })  : _seed = seed,
        _random = random ?? math.Random() {
    _newRun();
  }

  final GameMode mode;
  final bool ai;
  final String name;
  final String code;
  int? _seed;
  final math.Random _random;

  /// Tail first, head last.
  late List<Cell> snake;
  late Cell dir;
  late List<Cell> queue;
  late int grow;
  Cell? oldTail;
  Cell? food;
  Pickup? bonus;
  Pickup? power;
  late List<Cell> blocks;

  /// Boss fight: the papers in the air and on the board, and how many the snake has run into.
  final List<Paper> papers = [];
  int hits = 0;
  late int score, eaten, mult;
  late double comboT, comboMax;
  late Map<PowerType, double> fx;
  late double step, acc;
  bool dead = false;
  bool over = false;
  bool finished = false;
  double deadT = 0;
  double timeLeft = classRoundSeconds;

  final List<GameEvent> events = [];

  bool get wraps => mode == GameMode.wrap;
  Cell get head => snake.last;
  bool active(PowerType p) => (fx[p] ?? 0) > 0;
  double get stepMs => step * (active(PowerType.slow) ? 1.55 : 1);

  /// How far the snake is between two cells, 0 to 1. The painter uses it to glide.
  double get progress => dead ? 1 : math.min(1, acc / stepMs);

  static List<Cell> _startSnake() => [const Cell(5, 10), const Cell(6, 10), const Cell(7, 10), const Cell(8, 10)];

  void _newRun() {
    snake = _startSnake();
    dir = const Cell(1, 0);
    queue = [];
    grow = 0;
    oldTail = null;
    bonus = null;
    power = null;
    blocks = [];
    papers.clear();
    hits = 0;
    score = 0;
    eaten = 0;
    mult = 1;
    comboT = 0;
    comboMax = 4.5;
    fx = {PowerType.ghost: 0, PowerType.slow: 0, PowerType.doublePoints: 0};
    step = 135;
    acc = 0;
    dead = false;
    over = false;
    food = null;
    food = freeCell();
  }

  /// Class challenge only: a crash costs length and combo, never the score.
  void _respawn() {
    snake = _startSnake();
    dir = const Cell(1, 0);
    queue = [];
    grow = 0;
    oldTail = null;
    mult = 1;
    comboT = 0;
    fx = {PowerType.ghost: 0, PowerType.slow: 0, PowerType.doublePoints: 0};
    step = 135;
    acc = 0;
    dead = false;
    bonus = null;
    power = null;
    var f = food;
    food = null;
    if (f == null || occupied(f.x, f.y)) f = freeCell();
    food = f;
  }

  double _rnd() {
    final s = _seed;
    if (s == null) return _random.nextDouble();
    final next = (s + 0x6D2B79F5) & 0xffffffff;
    _seed = next;
    var t = imul32(next ^ (next >>> 15), next | 1);
    t ^= (t + imul32(t ^ (t >>> 7), t | 61)) & 0xffffffff;
    return ((t ^ (t >>> 14)) & 0xffffffff) / 4294967296;
  }

  bool occupied(int x, int y) {
    final c = Cell(x, y);
    return snake.contains(c) || blocks.contains(c) || food == c || bonus?.cell == c || power?.cell == c || papers.any((p) => p.cell == c);
  }

  Cell? freeCell({bool awayFromHead = false}) {
    for (var n = 0; n < 600; n++) {
      final x = (_rnd() * gridSize).floor(), y = (_rnd() * gridSize).floor();
      if (occupied(x, y)) continue;
      if (awayFromHead && (x - head.x).abs() + (y - head.y).abs() < 6) continue;
      return Cell(x, y);
    }
    return null;
  }

  /// Boss fight: the teacher throws [n] papers. Each one lands after [warn] seconds on a free square,
  /// away from the snake's head and from the lane a snake restarts in. Returns how many were thrown.
  int dropPapers(int n, double warn, {bool exam = false, double from = 0.5}) {
    var thrown = 0;
    for (var k = 0; k < n; k++) {
      for (var tries = 0; tries < 60; tries++) {
        final x = _random.nextInt(gridSize), y = _random.nextInt(gridSize);
        if (occupied(x, y) || (x - head.x).abs() + (y - head.y).abs() < 5 || (y == 10 && x >= 3 && x <= 12)) continue;
        papers.add(Paper(Cell(x, y), warn + k * 0.05, exam ? examPaperSeconds : quizPaperSeconds, (_random.nextDouble() - 0.5) * 0.5, exam, from));
        thrown++;
        break;
      }
    }
    return thrown;
  }

  void _papersTick(double dt) {
    for (var i = papers.length - 1; i >= 0; i--) {
      final p = papers[i];
      if (p.warn > 0) {
        p.warn -= dt;
        if (p.warn > 0) continue;
        if (snake.contains(p.cell)) {
          papers.removeAt(i); // it would land on the snake: this one misses
        } else {
          events.add(GameEvent(EventKind.paper, p.cell));
        }
      } else if ((p.ttl -= dt) <= 0) {
        papers.removeAt(i);
      }
    }
  }

  /// Ask for a turn. Up to three are remembered so quick corners are not lost.
  void turn(Cell d) {
    if (queue.length < 3) queue.add(d);
  }

  /// Advance the clock by [dt] seconds.
  void update(double dt, {Cell Function(Engine)? pilot}) {
    if (over || finished) return;
    if (mode == GameMode.classChallenge) {
      timeLeft -= dt;
      if (timeLeft <= 0) {
        timeLeft = 0;
        finished = true;
        return;
      }
    }
    if (papers.isNotEmpty) _papersTick(dt);
    if (dead) {
      deadT -= dt;
      if (deadT <= 0) {
        if (ai) {
          _newRun();
        } else if (mode == GameMode.classChallenge) {
          _respawn();
        } else {
          over = true;
        }
      }
      return;
    }
    acc += dt * 1000;
    var guard = 0;
    while (acc >= stepMs && !dead && guard++ < 5) {
      acc -= stepMs;
      tick(pilot: pilot);
    }
    if (comboT > 0) {
      comboT -= dt;
      if (comboT <= 0) mult = 1;
    }
    for (final k in fx.keys.toList()) {
      if (fx[k]! > 0) fx[k] = math.max(0, fx[k]! - dt);
    }
    final b = bonus;
    if (b != null && (b.ttl -= dt) <= 0) bonus = null;
    final p = power;
    if (p != null && (p.ttl -= dt) <= 0) power = null;
  }

  /// Move the snake one cell.
  void tick({Cell Function(Engine)? pilot}) {
    if (dead) return;
    if (pilot != null) {
      dir = pilot(this);
    } else {
      while (queue.isNotEmpty) {
        final q = queue.removeAt(0);
        final reverse = q.x == -dir.x && q.y == -dir.y;
        if (!reverse && q != dir) {
          dir = q;
          break;
        }
      }
    }
    var nx = head.x + dir.x, ny = head.y + dir.y;
    if (wraps) {
      nx = (nx + gridSize) % gridSize;
      ny = (ny + gridSize) % gridSize;
    } else if (nx < 0 || ny < 0 || nx >= gridSize || ny >= gridSize) {
      return _die();
    }
    final next = Cell(nx, ny);
    if (blocks.contains(next)) return _die();
    final paper = papers.indexWhere((p) => p.landed && p.cell == next);
    if (paper >= 0) {
      // Running into a paper costs length and combo like any crash, and counts against the exam grade.
      papers.removeAt(paper);
      hits++;
      events.add(GameEvent(EventKind.paper, next));
      return _die();
    }
    if (!active(PowerType.ghost)) {
      // The tail cell is about to move away, unless the snake is growing.
      for (var i = grow > 0 ? 0 : 1; i < snake.length; i++) {
        if (snake[i] == next) return _die();
      }
    }

    snake.add(next);
    if (grow > 0) {
      grow--;
      oldTail = null;
    } else {
      oldTail = snake.removeAt(0);
    }

    final dbl = active(PowerType.doublePoints) ? 2 : 1;
    if (food == next) {
      final pts = 10 * mult * dbl;
      score += pts;
      eaten++;
      grow++;
      events.add(GameEvent(EventKind.eat, next, text: '+$pts'));
      mult = math.min(8, mult + 1);
      comboMax = math.max(2.4, 4.5 - eaten * 0.03);
      comboT = comboMax;
      step = math.max(68, step * 0.986);
      food = freeCell();
      if (eaten % 5 == 0 && bonus == null) {
        final c = freeCell();
        if (c != null) bonus = Pickup(c, bonusSeconds);
      }
      if (power == null && eaten > 2 && _rnd() < 0.24) {
        final c = freeCell();
        final types = [PowerType.ghost, PowerType.slow, PowerType.doublePoints];
        if (snake.length > 9) types.addAll([PowerType.trim, PowerType.trim]);
        if (c != null) power = Pickup(c, powerOnBoardSeconds, types[(_rnd() * types.length).floor()]);
      }
      if (mode == GameMode.gauntlet && eaten % 4 == 0) {
        final c = freeCell(awayFromHead: true);
        if (c != null) {
          blocks.add(c);
          events.add(GameEvent(EventKind.block, c));
        }
      }
    }
    if (bonus?.cell == next) {
      final pts = 50 * mult * dbl;
      score += pts;
      bonus = null;
      comboT = comboMax;
      events.add(GameEvent(EventKind.bonus, next, text: '+$pts'));
    }
    final p = power;
    if (p != null && p.cell == next) {
      final type = p.type!;
      power = null;
      if (type == PowerType.trim) {
        final cut = math.min(5, snake.length - 3);
        snake.removeRange(0, cut);
        oldTail = null;
        grow = 0;
        score += 25 * dbl;
      } else {
        fx[type] = powerSeconds[type]!;
      }
      events.add(GameEvent(EventKind.power, next, text: powerLabels[type]!, power: type));
    }
  }

  void _die() {
    dead = true;
    acc = 0;
    deadT = ai ? 1.6 : (mode == GameMode.classChallenge ? 1.1 : 0.75);
    events.add(GameEvent(EventKind.die, head));
  }
}
