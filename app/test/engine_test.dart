import 'package:coil_app/game/ai.dart';
import 'package:coil_app/game/engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('check code matches the web version', () {
    expect(checkCode('KMRT', 'Sawda', 30), 'HH2');
    expect(checkCode('kmrt', '  sawda ', 30), 'HH2');
    expect(checkCode('KMRT', 'Sawda', 31), isNot('HH2'));
  });

  test('a class code gives the same opening board as the web version', () {
    expect(classSeed('KMRT'), 383391608);
    final e = Engine(mode: GameMode.classChallenge, seed: classSeed('KMRT'));
    expect(e.food, const Cell(7, 9));
  });

  test('walls end the run', () {
    final e = Engine(mode: GameMode.walls)..food = const Cell(0, 0);
    for (var i = 0; i < 11; i++) {
      e.tick();
    }
    expect(e.dead, isFalse);
    expect(e.head, const Cell(19, 10));
    e.tick();
    expect(e.dead, isTrue);
  });

  test('wrap mode comes back on the other side', () {
    final e = Engine(mode: GameMode.wrap)..food = const Cell(0, 0);
    for (var i = 0; i < 12; i++) {
      e.tick();
    }
    expect(e.dead, isFalse);
    expect(e.head, const Cell(0, 10));
  });

  test('eating scores, grows and raises the combo', () {
    final e = Engine(mode: GameMode.walls)..food = const Cell(9, 10);
    e.tick();
    expect(e.score, 10);
    expect(e.mult, 2);
    e.food = const Cell(0, 0);
    e.tick();
    expect(e.snake.length, 5);
  });

  test('a reverse turn is ignored', () {
    final e = Engine(mode: GameMode.walls)..food = const Cell(0, 0);
    e.turn(const Cell(-1, 0));
    e.tick();
    expect(e.head, const Cell(9, 10));
    expect(e.dead, isFalse);
  });

  test('biting yourself ends the run, unless ghost is active', () {
    Engine coiled() => Engine(mode: GameMode.walls)
      ..food = const Cell(0, 0)
      ..snake = [const Cell(5, 10), const Cell(5, 11), const Cell(6, 11), const Cell(7, 11), const Cell(7, 10), const Cell(6, 10)]
      ..dir = const Cell(-1, 0)
      ..grow = 1;
    final a = coiled()..tick();
    expect(a.dead, isTrue);
    final b = coiled()..fx[PowerType.ghost] = 5;
    b.tick();
    expect(b.dead, isFalse);
  });

  test('a class challenge crash keeps the score and the clock ends the round', () {
    final e = Engine(mode: GameMode.classChallenge, seed: 1)..food = const Cell(9, 10);
    e.tick();
    e.food = const Cell(0, 0);
    for (var i = 0; i < 12; i++) {
      e.tick();
    }
    expect(e.dead, isTrue);
    e.update(2);
    expect(e.dead, isFalse);
    expect(e.score, 10);
    expect(e.snake.length, 4);
    e.update(classRoundSeconds);
    expect(e.finished, isTrue);
  });

  test('boss fight: papers land away from the snake and the restart lane', () {
    final e = Engine(mode: GameMode.classChallenge, seed: 1)..food = const Cell(0, 0);
    expect(e.dropPapers(8, 1.4, exam: true, from: 0.2), 8);
    expect(e.papers.length, 8);
    for (final p in e.papers) {
      expect(p.landed, isFalse);
      expect(p.exam, isTrue);
      expect(p.from, 0.2);
      expect((p.cell.x - e.head.x).abs() + (p.cell.y - e.head.y).abs(), greaterThanOrEqualTo(5));
      expect(p.cell.y == 10 && p.cell.x >= 3 && p.cell.x <= 12, isFalse);
    }
    expect(e.papers.map((p) => p.cell).toSet().length, 8); // never two on one square
    e.update(0.05);
    expect(e.papers.any((p) => p.landed), isFalse); // still in the air
  });

  test('boss fight: running into a landed paper is a hit, and the round goes on', () {
    final e = Engine(mode: GameMode.classChallenge, seed: 1)..food = const Cell(9, 10);
    e.tick(); // eats: 10 points
    e.food = const Cell(0, 0);
    e.papers.add(Paper(const Cell(12, 10), 0.05, quizPaperSeconds.toDouble(), 0, false, 0.5));
    e.update(0.06);
    expect(e.papers.single.landed, isTrue);
    expect(e.events.any((ev) => ev.kind == EventKind.paper), isTrue);
    e.tick();
    e.tick();
    expect(e.dead, isFalse);
    e.tick(); // into the paper
    expect(e.dead, isTrue);
    expect(e.hits, 1);
    expect(e.papers, isEmpty);
    e.update(2); // back on the board, score kept, the hit still counts
    expect(e.dead, isFalse);
    expect(e.score, 10);
    expect(e.hits, 1);
  });

  test('boss fight: a paper in the air does no harm, one that would land on the snake misses, and papers are cleared away', () {
    final e = Engine(mode: GameMode.classChallenge, seed: 1)..food = const Cell(0, 0);
    e.papers.add(Paper(const Cell(9, 10), 5, 7, 0, false, 0.5)); // still flying when the snake passes
    e.tick();
    expect(e.dead, isFalse);
    expect(e.hits, 0);
    e.papers
      ..clear()
      ..add(Paper(e.head, 0.02, 7, 0, true, 0.5));
    e.update(0.03);
    expect(e.papers, isEmpty);
    expect(e.hits, 0);
    e.papers.add(Paper(const Cell(1, 1), 0.02, 0.3, 0, false, 0.5));
    e.update(0.03);
    expect(e.papers.single.landed, isTrue);
    e.update(0.1);
    e.update(0.1);
    e.update(0.12);
    expect(e.papers, isEmpty);
  });

  test('the autopilot survives and scores', () {
    final e = Engine(mode: GameMode.walls, ai: true);
    var best = 0;
    for (var i = 0; i < 3000; i++) {
      e.update(0.1, pilot: chooseAiMove);
      if (e.score > best) best = e.score;
    }
    expect(best, greaterThan(300));
  });
}
