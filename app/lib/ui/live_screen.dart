// A live class from the player's seat: the lobby, the countdown, the round and the result.
// In a boss fight the teacher stands above the board and throws papers into it.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../game/engine.dart';
import '../live/net.dart';
import '../live/player.dart';
import '../live/protocol.dart';
import '../store.dart';
import 'boss.dart';
import 'dpad.dart';
import 'game_board.dart';
import 'game_screen.dart';
import 'palette.dart';

/// What the screen hands back when it closes on its own.
enum LiveExit { removed }

/// Keeps the screen from sleeping while a class is on. Quietly does nothing where that is not possible.
void keepAwake(bool on) {
  try {
    (on ? WakelockPlus.enable() : WakelockPlus.disable()).catchError((Object _) {});
  } catch (_) {}
}

/// This phone's id in live classes. It stays the same so a restart rejoins as the same player.
String playerId() {
  var id = Store.text('pid');
  if (!validId(id)) {
    id = randomId();
    Store.setText('pid', id);
  }
  return id;
}

class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key, required this.name, required this.code, this.open = openLiveNet, this.clock});

  final String name;
  final String code;

  /// How to reach the live room, and the time in milliseconds. Tests pass stand-ins.
  final LinkOpener open;
  final int Function()? clock;

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> with WidgetsBindingObserver {
  late final LivePlayer _player;
  late Engine _engine;
  Offset? _swipeFrom;
  int _lastCount = 0;
  bool _closing = false;
  final FocusNode _focus = FocusNode();
  final GlobalKey _boardKey = GlobalKey();

  // Boss fight: how long the teacher has walked, the pose he holds while he throws, and the room he has.
  double _walk = 0, _poseLeft = 0, _lastElapsed = 0, _side = 0, _room = 0;
  String _pose = '';
  bool _pictures = false;

  /// Where the teacher stands along the top of the board. He strolls from side to side.
  double get _teacherAt => _side * (0.5 + 0.36 * math.sin(_walk * 0.6));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    keepAwake(true);
    _engine = Engine(mode: GameMode.walls, ai: true);
    _player = LivePlayer(id: playerId(), name: widget.name, code: widget.code, open: widget.open, clock: widget.clock)
      ..onStart = _startRound
      ..onKicked = _removed
      ..join();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pictures) return;
    _pictures = true; // ready before a boss fight starts
    for (final a in [bossIdle, bossAttack, bossTaunt, bossTitle]) {
      precacheImage(AssetImage(a), context, onError: (_, _) {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    keepAwake(false);
    _player.leave();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _player.wake();
  }

  void _startRound(int round, double secondsLeft) {
    HapticFeedback.mediumImpact();
    _walk = 0;
    _poseLeft = 0;
    _pose = '';
    _lastElapsed = liveRoundSeconds - secondsLeft;
    setState(() {
      _engine = Engine(mode: GameMode.classChallenge, seed: liveSeed(widget.code, round), name: widget.name, code: widget.code)..timeLeft = secondsLeft;
    });
  }

  void _removed() {
    if (_closing || !mounted) return;
    _closing = true;
    Navigator.of(context).pop(LiveExit.removed);
  }

  void _onFrame() {
    final p = _player, e = _engine;
    if (p.playing) p.score = e.score;
    p.tick();
    if (p.playing && p.bossFight && identical(e, _engine)) _bossFrame(e);
    if (p.playing && identical(e, _engine)) {
      e.timeLeft = p.clampTime(e.timeLeft);
      if (e.finished) {
        p.finish(e.score, hits: e.hits);
        HapticFeedback.mediumImpact();
      }
    }
    // Back in the lobby after a round: let the autopilot play behind the card again.
    if (!p.playing && p.fin == null && !_engine.ai) _engine = Engine(mode: GameMode.walls, ai: true);
    final count = p.view().count;
    if (count != 0 && count != _lastCount) HapticFeedback.selectionClick();
    _lastCount = count;
    if (mounted) setState(() {});
  }

  /// Boss fight: the teacher walks, and stands still for a moment whenever a throw is due.
  void _bossFrame(Engine e) {
    final elapsed = liveRoundSeconds - e.timeLeft, dt = (elapsed - _lastElapsed).clamp(0.0, 0.1);
    _lastElapsed = elapsed;
    if (_poseLeft > 0) {
      _poseLeft -= dt;
    } else {
      _walk += dt;
    }
    for (final t in _player.takeThrows()) {
      _pose = t.exam ? 'e' : 'q';
      _poseLeft = 2.6;
      e.dropPapers(t.papers, t.lands, exam: t.exam, from: TeacherStage.hand(_teacherAt, _room, _side, t.exam));
      HapticFeedback.mediumImpact();
    }
  }

  void _turn(Cell d) {
    if (_player.playing) _engine.turn(d);
  }

  void _playAlone() {
    _closing = true;
    _player.leave();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => GameScreen(mode: GameMode.classChallenge, name: widget.name, code: widget.code)),
    );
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
    final e = _engine, p = _player;
    final playing = p.playing, boss = playing && p.bossFight;
    final view = p.view();
    final seconds = e.timeLeft.ceil();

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
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: const Icon(Icons.arrow_back_rounded),
                            tooltip: 'Leave the class',
                          ),
                          // The title gives way first, so the numbers always fit on a narrow phone.
                          Expanded(
                            child: Text('Class',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Palette.saffron, fontSize: 22, fontWeight: FontWeight.w900)),
                          ),
                          if (playing) ...[
                            LiveStat('Score', '${e.score}'),
                            const SizedBox(width: 16),
                            LiveStat('Length', '${e.snake.length}'),
                            const SizedBox(width: 16),
                            LiveStat('Time', '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}'),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: LayoutBuilder(builder: (context, box) {
                          // In a boss fight the board gives up a strip above it, where the teacher stands.
                          final room = boss ? (box.maxHeight * 0.19).clamp(54.0, 112.0) : 0.0;
                          final side = math.max(0.0, math.min(box.maxWidth, box.maxHeight - room));
                          _room = room;
                          _side = side;
                          final board = Stack(
                            fit: StackFit.expand,
                            children: [
                              GameBoard(key: _boardKey, engine: e, onFrame: _onFrame),
                              if (!playing) _card(view.result ? _resultCard(view) : _lobbyCard(view)),
                            ],
                          );
                          return Center(
                            child: boss
                                ? TeacherStage(engine: e, board: board, side: side, room: room, at: _teacherAt, kind: _poseLeft > 0 ? _pose : '')
                                : SizedBox(width: side, height: side, child: board),
                          );
                        }),
                      ),
                      const SizedBox(height: 10),
                      // The arrow pad keeps its place in the lobby too, so the board does not jump when the round starts.
                      Opacity(
                        opacity: playing ? 1 : 0.35,
                        child: IgnorePointer(ignoring: !playing, child: DPad(onTurn: _turn)),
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

  List<Widget> _lobbyCard(PlayerView v) => [
        Text(widget.name.toUpperCase(),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Palette.saffron, letterSpacing: 1.6, fontSize: 12, fontWeight: FontWeight.w700)),
        if (v.boss && v.count > 0)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(bossTitle, key: const ValueKey('boss-title'), semanticLabel: 'Boss fight against $bossName'),
            ),
          )
        else
          Text(v.head, textAlign: TextAlign.center, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, height: 1)),
        if (v.count > 0)
          Semantics(
            liveRegion: true,
            label: 'Starting in ${v.count}',
            child: ExcludeSemantics(
              child: Text('${v.count}', style: TextStyle(color: Palette.mint, fontSize: v.boss ? 60 : 96, fontWeight: FontWeight.w900, height: 1)),
            ),
          ),
        if (v.text.isNotEmpty) Text(v.text, textAlign: TextAlign.center),
        if (v.names.isNotEmpty)
          Text(v.names.join(' · '),
              textAlign: TextAlign.center, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palette.dim, fontSize: 13)),
        if (v.solo) FilledButton(onPressed: _playAlone, child: const Text('PLAY ON MY OWN')),
        OutlinedButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('LEAVE')),
      ];

  List<Widget> _resultCard(PlayerView v) => [
        if (v.boss)
          // After a boss fight: the teacher, and an exam grade from the papers that hit you.
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(bossFailed(v.hits) ? bossTaunt : bossIdle, height: 84, fit: BoxFit.fitHeight, excludeFromSemantics: true),
              const SizedBox(width: 12),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(bossFailed(v.hits) ? 'Failed!' : 'Class dismissed!', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, height: 1)),
                    const SizedBox(height: 6),
                    Text('Exam grade ${bossGrade(v.hits)}', style: const TextStyle(color: Palette.saffron, fontSize: 18, fontWeight: FontWeight.w900, height: 1)),
                  ],
                ),
              ),
            ],
          )
        else
          const Text('Time!', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900, height: 1)),
        Text('${_player.fin?.score ?? 0}', style: TextStyle(color: Palette.mint, fontSize: v.boss ? 44 : 56, fontWeight: FontWeight.w900, height: 1)),
        Text(v.text, textAlign: TextAlign.center),
        if (v.top.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Column(
              children: [
                for (final r in v.top)
                  Container(
                    margin: const EdgeInsets.symmetric(vertical: 2),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: r.me ? Palette.mint : null,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: DefaultTextStyle.merge(
                      style: TextStyle(color: r.me ? Palette.night : Palette.cream, fontWeight: FontWeight.w700),
                      child: Row(
                        children: [
                          Expanded(child: Text('${r.place}. ${r.name}', overflow: TextOverflow.ellipsis)),
                          Text('${r.score}'),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        OutlinedButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('LEAVE')),
      ];

  Widget _card(List<Widget> children) {
    return Container(
      decoration: BoxDecoration(color: Palette.night.withValues(alpha: 0.86), borderRadius: BorderRadius.circular(14)),
      padding: const EdgeInsets.all(14),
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
}

class LiveStat extends StatelessWidget {
  const LiveStat(this.label, this.value, {super.key});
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
