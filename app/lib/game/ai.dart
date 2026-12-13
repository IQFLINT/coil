// The autopilot: take the shortest path to the food, unless that path boxes the snake in.
import 'engine.dart';

const List<Cell> _dirs = [Cell(1, 0), Cell(-1, 0), Cell(0, 1), Cell(0, -1)];

class _Option {
  _Option(this.dir, this.dist, this.area);
  final Cell dir;
  final int dist;
  final int area;
}

Cell chooseAiMove(Engine e) {
  const n = gridSize;
  final grid = List<bool>.filled(n * n, false);
  for (var i = e.grow > 0 ? 0 : 1; i < e.snake.length; i++) {
    grid[e.snake[i].y * n + e.snake[i].x] = true;
  }
  for (final b in e.blocks) {
    grid[b.y * n + b.x] = true;
  }

  int neighbour(int x, int y, Cell d) {
    var ax = x + d.x, ay = y + d.y;
    if (e.wraps) {
      ax = (ax + n) % n;
      ay = (ay + n) % n;
    } else if (ax < 0 || ay < 0 || ax >= n || ay >= n) {
      return -1;
    }
    return ay * n + ax;
  }

  // Distance from every free cell to the thing worth eating.
  final power = e.power;
  final goal = e.bonus?.cell ?? (power != null && power.type != PowerType.trim ? power.cell : null) ?? e.food;
  final dist = List<int>.filled(n * n, -1);
  if (goal != null) {
    final queue = <int>[goal.y * n + goal.x];
    dist[queue.first] = 0;
    for (var qi = 0; qi < queue.length; qi++) {
      final cur = queue[qi];
      for (final d in _dirs) {
        final nb = neighbour(cur % n, cur ~/ n, d);
        if (nb >= 0 && !grid[nb] && dist[nb] < 0) {
          dist[nb] = dist[cur] + 1;
          queue.add(nb);
        }
      }
    }
  }

  // How much open space a move leads into.
  int area(int start) {
    final seen = List<bool>.filled(n * n, false);
    final stack = <int>[start];
    seen[start] = true;
    final cap = e.snake.length + 12;
    var count = 0;
    while (stack.isNotEmpty && count < cap) {
      final cur = stack.removeLast();
      count++;
      for (final d in _dirs) {
        final nb = neighbour(cur % n, cur ~/ n, d);
        if (nb >= 0 && !grid[nb] && !seen[nb]) {
          seen[nb] = true;
          stack.add(nb);
        }
      }
    }
    return count;
  }

  final options = <_Option>[];
  for (final d in _dirs) {
    if (d.x == -e.dir.x && d.y == -e.dir.y) continue;
    final c = neighbour(e.head.x, e.head.y, d);
    if (c < 0 || grid[c]) continue;
    options.add(_Option(d, dist[c] < 0 ? 9999 : dist[c], area(c)));
  }
  if (options.isEmpty) return e.dir;
  final room = e.snake.length + 2;
  final safe = options.where((o) => o.area >= room).toList();
  if (safe.isNotEmpty) {
    safe.sort((a, b) => a.dist.compareTo(b.dist));
    return safe.first.dir;
  }
  options.sort((a, b) => b.area.compareTo(a.area));
  return options.first.dir;
}
