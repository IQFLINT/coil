// One run of the game: score strip, board, arrow pad, and the pause and result cards.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../game/engine.dart';
import '../store.dart';
import 'dpad.dart';
import 'game_board.dart';
import 'palette.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({super.key, required this.mode, this.watch = false, this.name = '', this.code = ''});

  final GameMode mode;
  final bool watch;
  final String name;
  final String code;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  late Engine _engine;
  bool _paused = false;
  bool _newBest = false;
  bool _resultSaved = false;
  Offset? _swipeFrom;
  final FocusNode _focus = FocusNode();

  bool get _isClass => widget.mode == GameMode.classChallenge;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _start() {
    _engine = Engine(
      mode: widget.mode,
      ai: widget.watch,
      seed: _isClass ? classSeed(widget.code) : null,
      name: widget.name,
      code: widget.code,
    );
    _paused = false;
    _newBest = false;
    _resultSaved = false;
  }

  void _onFrame() {
    if (_engine.over && !_resultSaved) {
      _resultSaved = true;
      if (_engine.score > Store.best(widget.mode)) {
        Store.setBest(widget.mode, _engine.score);
        _newBest = true;
      }
    }
    if (mounted) setState(() {});
  }

  void _turn(Cell d) {
    if (widget.watch || _paused) return;
    _engine.turn(d);
  }

  void _togglePause() {
    if (_isClass || widget.watch || _engine.over) return;
    setState(() => _paused = !_paused);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final k = event.logicalKey;
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.keyW) {
      _turn(const Cell(0, -1));
    } else if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.keyS) {
      _turn(const Cell(0, 1));
    } else if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.keyA) {
      _turn(const Cell(-1, 0));
    } else if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.keyD) {
      _turn(const Cell(1, 0));
    } else if (k == LogicalKeyboardKey.space) {
      _togglePause();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _onPanUpdate(DragUpdateDetails d) {
    final from = _swipeFrom;
    if (from == null) return;
    final delta = d.globalPosition - from;
    if (delta.dx.abs() < 18 && delta.dy.abs() < 18) return;
    _turn(delta.dx.abs() > delta.dy.abs() ? Cell(delta.dx > 0 ? 1 : -1, 0) : Cell(0, delta.dy > 0 ? 1 : -1));
    _swipeFrom = d.globalPosition;
  }

  @override
  Widget build(BuildContext context) {
    final e = _engine;
    final seconds = e.timeLeft.ceil();
    final third = _isClass
        ? _Stat('Time', '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}')
        : _Stat('Best', '${e.score > Store.best(widget.mode) && !e.ai ? e.score : Store.best(widget.mode)}');

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        body: SafeArea(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (d) => _swipeFrom = d.globalPosition,
            onPanUpdate: _onPanUpdate,
            onPanEnd: (_) => _swipeFrom = null,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.arrow_back_rounded),
                            tooltip: 'Back to the menu',
                          ),
                          // The title gives way first, so the numbers always fit on a narrow phone.
                          Expanded(
                            child: Text(widget.watch ? 'Autopilot' : modeNames[widget.mode]!,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Palette.saffron, fontSize: 22, fontWeight: FontWeight.w900)),
                          ),
                          _Stat('Score', '${e.score}'),
                          const SizedBox(width: 16),
                          _Stat('Length', '${e.snake.length}'),
                          const SizedBox(width: 16),
                          third,
                        ],
                      ),
                      const SizedBox(height: 8),
                      _ComboRow(engine: e),
                      const SizedBox(height: 10),
                      Expanded(
                        child: Center(
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                GameBoard(engine: e, paused: _paused, onFrame: _onFrame),
                                if (_paused) _card([_title('Paused'), _primary('Resume', _togglePause)]),
                                if (e.over)
                                  _card([
                                    _title('Game over'),
                                    _bigNumber('${e.score}'),
                                    Text(_newBest ? 'NEW BEST IN ${modeNames[widget.mode]!.toUpperCase()}' : 'BEST: ${Store.best(widget.mode)}',
                                        style: const TextStyle(color: Palette.saffron, letterSpacing: 1.6, fontSize: 12, fontWeight: FontWeight.w700)),
                                    _primary('Play again', () => setState(_start)),
                                  ]),
                                if (e.finished)
                                  _card([
                                    _title('Time!'),
                                    Text(e.name),
                                    _bigNumber('${e.score}'),
                                    const Text('Check code', style: TextStyle(color: Palette.dim, fontSize: 12)),
                                    Text(checkCode(e.code, e.name, e.score),
                                        style: const TextStyle(color: Palette.saffron, fontSize: 40, fontWeight: FontWeight.w900, letterSpacing: 6)),
                                    const Text('Give your host your score and check code.',
                                        textAlign: TextAlign.center, style: TextStyle(color: Palette.dim, fontSize: 12)),
                                    _primary('Go again', () => setState(_start)),
                                  ]),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (!widget.watch)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            DPad(onTurn: _turn),
                            if (!_isClass) ...[
                              const SizedBox(width: 18),
                              OutlinedButton(onPressed: _togglePause, child: Text(_paused ? 'RESUME' : 'PAUSE')),
                            ],
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(List<Widget> children) {
    return Container(
      decoration: BoxDecoration(color: Palette.night.withValues(alpha: 0.78), borderRadius: BorderRadius.circular(14)),
      padding: const EdgeInsets.all(16),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final w in children) Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: w),
            ],
          ),
        ),
      ),
    );
  }

  Widget _title(String text) => Text(text, style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w900, height: 1));
  Widget _bigNumber(String text) => Text(text, style: const TextStyle(color: Palette.mint, fontSize: 60, fontWeight: FontWeight.w900, height: 1));
  Widget _primary(String label, VoidCallback onTap) => FilledButton(onPressed: onTap, child: Text(label.toUpperCase()));
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(label.toUpperCase(), style: const TextStyle(color: Palette.dim, fontSize: 10, letterSpacing: 1.4, fontWeight: FontWeight.w700)),
        Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, fontFeatures: [FontFeature.tabularFigures()])),
      ],
    );
  }
}

/// Combo multiplier, the time left to keep it, and any running power-ups.
class _ComboRow extends StatelessWidget {
  const _ComboRow({required this.engine});
  final Engine engine;

  @override
  Widget build(BuildContext context) {
    final e = engine;
    return Row(
      children: [
        SizedBox(width: 34, child: Text('×${e.mult}', style: const TextStyle(color: Palette.mint, fontWeight: FontWeight.w900, fontSize: 16))),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: e.comboT > 0 ? (e.comboT / e.comboMax).clamp(0.0, 1.0) : 0,
              minHeight: 5,
              color: Palette.mint,
              backgroundColor: Palette.cream.withValues(alpha: 0.1),
            ),
          ),
        ),
        for (final entry in e.fx.entries)
          if (entry.value > 0)
            Container(
              margin: const EdgeInsets.only(left: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: Palette.power(entry.key), borderRadius: BorderRadius.circular(99)),
              child: Text('${powerLabels[entry.key]!.toUpperCase()} ${entry.value.ceil()}',
                  style: const TextStyle(color: Palette.night, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
            ),
      ],
    );
  }
}
