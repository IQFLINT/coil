// The menu: the autopilot plays behind the title while you pick a mode.
import 'package:flutter/material.dart';

import '../game/engine.dart';
import '../game/host.dart';
import '../store.dart';
import 'game_board.dart';
import 'game_screen.dart';
import 'host_screen.dart';
import 'live_screen.dart';
import 'palette.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _modes = [GameMode.walls, GameMode.wrap, GameMode.gauntlet];
  late GameMode _mode;
  late Engine _demo;
  bool _away = false;

  @override
  void initState() {
    super.initState();
    _mode = _modes.firstWhere((m) => m.name == Store.text('mode'), orElse: () => GameMode.walls);
    _demo = Engine(mode: _mode, ai: true);
  }

  void _pick(GameMode mode) {
    Store.setText('mode', mode.name);
    setState(() {
      _mode = mode;
      _demo = Engine(mode: mode, ai: true);
    });
  }

  Future<void> _open(Widget screen) async {
    setState(() => _away = true);
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) setState(() => _away = false);
  }

  Future<void> _joinClass() async {
    final name = TextEditingController(text: Store.text('name'));
    final formKey = GlobalKey<FormState>();
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Palette.board,
        title: const Text('Class challenge', style: TextStyle(fontWeight: FontWeight.w900)),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Type your name to join the class. Everyone waits in the lobby, then plays the same two minutes together. A crash costs your length and combo, never your score.'),
              const SizedBox(height: 12),
              TextFormField(
                controller: name,
                maxLength: 16,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Your name', counterText: ''),
                autofocus: true,
                validator: (v) => cleanName(v ?? '').isEmpty ? 'Type your name' : null,
                onFieldSubmitted: (_) {
                  if (formKey.currentState!.validate()) Navigator.of(context).pop(true);
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('BACK')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.of(context).pop(true);
            },
            child: const Text('JOIN'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    final n = cleanName(name.text);
    const c = defaultClassCode;
    Store.setText('name', n);
    setState(() => _away = true);
    final exit = await Navigator.of(context).push(MaterialPageRoute<LiveExit>(builder: (_) => LiveScreen(name: n, code: c)));
    if (!mounted) return;
    setState(() => _away = false);
    if (exit == LiveExit.removed) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The host removed you from the class.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  const Text('Coil', style: TextStyle(color: Palette.saffron, fontSize: 84, fontWeight: FontWeight.w900, height: 0.9, letterSpacing: -2)),
                  const SizedBox(height: 8),
                  const Text("Eat berries, grow, and keep eating fast to build a combo up to ×8. Don't bite yourself.", textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 280),
                    child: GameBoard(engine: _demo, paused: _away),
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<GameMode>(
                    showSelectedIcon: false,
                    segments: [for (final m in _modes) ButtonSegment(value: m, label: Text(modeNames[m]!))],
                    selected: {_mode},
                    onSelectionChanged: (s) => _pick(s.first),
                  ),
                  const SizedBox(height: 8),
                  Text('${modeNotes[_mode]!} Best: ${Store.best(_mode)}',
                      textAlign: TextAlign.center, style: const TextStyle(color: Palette.dim, fontSize: 13)),
                  const SizedBox(height: 16),
                  FilledButton(
                    style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 44, vertical: 18)),
                    onPressed: () => _open(GameScreen(mode: _mode)),
                    child: const Text('PLAY', style: TextStyle(fontSize: 16)),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      OutlinedButton(onPressed: _joinClass, child: const Text('CLASS CHALLENGE')),
                      OutlinedButton(onPressed: () => _open(GameScreen(mode: _mode, watch: true)), child: const Text('WATCH THE AI')),
                      OutlinedButton(onPressed: () => _open(const HostScreen()), child: const Text('HOST A CLASS')),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text('Steer with the arrow buttons or by swiping.', style: TextStyle(color: Palette.dim, fontSize: 12.5)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
