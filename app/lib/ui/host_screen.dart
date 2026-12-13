// The host board: the QR code for the projector, the live lobby with its shared start,
// ranking and boss fight, and a form for scores typed in by hand when there is no internet.
// Everything is saved on this phone.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr/qr.dart';

import '../game/host.dart';
import '../live/host_room.dart';
import '../live/net.dart';
import '../live/protocol.dart';
import '../store.dart';
import 'boss.dart';
import 'live_screen.dart' show keepAwake;
import 'palette.dart';

class HostScreen extends StatefulWidget {
  const HostScreen({super.key, this.open = openLiveNet, this.clock});

  /// How to reach the live room, and the time in milliseconds. Tests pass stand-ins.
  final LinkOpener open;
  final int Function()? clock;

  @override
  State<HostScreen> createState() => _HostScreenState();
}

class _HostScreenState extends State<HostScreen> with WidgetsBindingObserver {
  late final HostBoard _board;
  late LiveHost _live;
  late final TextEditingController _link;
  final _name = TextEditingController();
  final _score = TextEditingController();
  final _check = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  final _nameFocus = FocusNode();
  Timer? _timer, _armTimer;
  String _armed = '', _lastThrow = '';
  int _lastCount = 0;

  /// Boss strength: 0 easy, 1 normal, 2 hard.
  int _level = 1;

  int get _now => widget.clock?.call() ?? DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    final saved = Store.text('host');
    _board = saved.isEmpty ? HostBoard() : HostBoard.decode(saved);
    _link = TextEditingController(text: _board.link);
    _level = const {'0': 0, '2': 2}[Store.text('boss')] ?? 1;
    _live = _newLive(_savedRoom());
    _live.open();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    WidgetsBinding.instance.addObserver(this);
    keepAwake(true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    keepAwake(false);
    _timer?.cancel();
    _armTimer?.cancel();
    _live.close();
    for (final c in [_link, _name, _score, _check]) {
      c.dispose();
    }
    _nameFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _live.wake();
  }

  /// The room as it was left, when it belongs to this class code.
  HostRoom _savedRoom() {
    try {
      final j = jsonDecode(Store.text('host_live')) as Map<String, dynamic>;
      if (j['code'] == _board.code) return HostRoom.fromJson(j['room'], now: _now);
    } catch (_) {}
    return HostRoom();
  }

  LiveHost _newLive(HostRoom room) {
    late final LiveHost host;
    host = LiveHost(
      code: _board.code,
      room: room,
      open: widget.open,
      clock: widget.clock,
      onSave: () => Store.setText('host_live', jsonEncode({'code': host.code, 'room': host.room.toJson()})),
    );
    return host;
  }

  void _tick() {
    _live.tick();
    final count = _live.count;
    if (count != 0 && count != _lastCount) HapticFeedback.selectionClick();
    if (count == 0 && _lastCount != 0 && _live.phase == 'play') HapticFeedback.mediumImpact();
    _lastCount = count;
    final throwing = _live.throwing;
    if (throwing.isNotEmpty && throwing != _lastThrow) HapticFeedback.mediumImpact();
    _lastThrow = throwing;
    if (mounted) setState(() {});
  }

  /// The website's address as people would type it.
  String get _address => _board.link.trim().replaceFirst(RegExp(r'^https?://'), '').replaceFirst(RegExp(r'[#?].*$'), '').replaceFirst(RegExp(r'/$'), '');

  void _change(VoidCallback edit) {
    setState(edit);
    Store.setText('host', _board.encode());
  }

  void _addResult() {
    if (!_formKey.currentState!.validate()) return;
    _change(() => _board.add(_name.text, int.tryParse(_score.text) ?? 0, _check.text));
    _name.clear();
    _score.clear();
    _check.clear();
    _nameFocus.requestFocus();
  }

  /// Asks first when there is something to lose.
  Future<void> _confirm(bool ask, String question, String yesLabel, VoidCallback action) async {
    if (ask) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: Palette.board,
          content: Text(question),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('KEEP')),
            FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(yesLabel)),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    _change(action);
  }

  /// The first tap on a name asks, the second removes the player.
  void _tapName(String id) {
    _armTimer?.cancel();
    setState(() {
      if (_armed == id) {
        _armed = '';
        _live.kick(id);
      } else {
        _armed = id;
        _armTimer = Timer(const Duration(milliseconds: 3500), () {
          if (mounted) setState(() => _armed = '');
        });
      }
    });
  }

  Future<void> _copyResults() async {
    await Clipboard.setData(ClipboardData(text: _live.resultsText()));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Results copied.')));
  }

  @override
  Widget build(BuildContext context) {
    final ranked = _board.ranked();
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                      tooltip: 'Back to the menu',
                    ),
                    const Text('Host board', style: TextStyle(color: Palette.saffron, fontSize: 24, fontWeight: FontWeight.w900)),
                  ],
                ),
                const SizedBox(height: 8),
                _panel(
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 300),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Scan to play', style: TextStyle(color: Palette.saffron, fontSize: 44, fontWeight: FontWeight.w900, height: 1)),
                            const SizedBox(height: 10),
                            Text.rich(
                              TextSpan(children: [
                                const TextSpan(text: 'No camera? Open '),
                                TextSpan(text: _address, style: const TextStyle(color: Palette.cream, fontWeight: FontWeight.w700)),
                                const TextSpan(text: ' or the Coil app, and tap Class challenge.'),
                              ]),
                              style: const TextStyle(color: Palette.dim, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      Semantics(
                        label: 'QR code that opens the game, ready to join the class',
                        child: SizedBox(width: 190, height: 190, child: CustomPaint(painter: QrPainter(_board.joinLink))),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _panel(_livePanel()),
                const SizedBox(height: 12),
                TextField(
                  controller: _link,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'Link the QR code opens'),
                  onChanged: (v) => _change(() => _board.link = v.trim().isEmpty ? defaultJoinLink : v.trim()),
                ),
                const SizedBox(height: 6),
                const Text('The room is always ready and the QR code never changes, so you can print or share it ahead of time.',
                    style: TextStyle(color: Palette.dim, fontSize: 12.5)),
                const SizedBox(height: 22),
                const _Heading('How a round works'),
                const Text('1. Show this screen. Everyone scans the QR code, or opens the game, and types a name.\n'
                    '2. Names appear in the lobby. Press Start round when everyone is in. A five-second countdown starts every phone at the same moment.\n'
                    '3. Everyone plays the same two minutes. Scores arrive here on their own, and the final ranking shows when time is up.'),
                const SizedBox(height: 6),
                const Text(
                    'Boss fight: the teacher stands above every board and throws quiz papers into it, then final exams near the end. '
                    'Running into a paper costs length and combo and lowers that player\'s exam grade. He cannot be beaten: the aim is to dodge his papers and top the class. '
                    'Press Pop quiz! or Final exam! to throw more yourself.',
                    style: TextStyle(color: Palette.dim, fontSize: 12.5)),
                const SizedBox(height: 6),
                const Text('Keep this screen open while a class is playing. Tap a name in the lobby twice to remove it.',
                    style: TextStyle(color: Palette.dim, fontSize: 12.5)),
                const SizedBox(height: 14),
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    expandedAlignment: Alignment.centerLeft,
                    iconColor: Palette.cream,
                    collapsedIconColor: Palette.cream,
                    title: const Text('No internet in the room? Add scores by hand', style: TextStyle(fontWeight: FontWeight.w800)),
                    children: [
                      const Text(
                          'Players who cannot reach the lobby can tap "Play on my own". They get a score and a three-character check code to give you. '
                          'The check code is worked out from the name and the score, so a mistyped or made-up score shows as not matching.',
                          style: TextStyle(color: Palette.dim, fontSize: 12.5)),
                      const SizedBox(height: 16),
                      const _Heading('Add a result'),
                      _addForm(),
                      const SizedBox(height: 10),
                      Align(alignment: Alignment.centerLeft, child: FilledButton(onPressed: _addResult, child: const Text('ADD'))),
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          const Expanded(child: _Heading('Scores added by hand')),
                          if (ranked.isNotEmpty)
                            TextButton(
                              onPressed: () => _confirm(true, 'Clear every score added by hand?', 'CLEAR', () => _board.results.clear()),
                              child: const Text('CLEAR'),
                            ),
                        ],
                      ),
                      if (ranked.isEmpty)
                        const Text('No results yet. The first score you add appears here.', style: TextStyle(color: Palette.dim))
                      else
                        for (var i = 0; i < ranked.length; i++) _row(i, ranked[i]),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _panel(Widget child) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Palette.board,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Palette.edge, width: 2),
        ),
        child: child,
      );

  /// The live room: who is in, the start button, the clock and the ranking.
  Widget _livePanel() {
    final live = _live, ph = live.phase, net = live.netState, list = live.roster(), round = live.room.round;
    final standing = live.standBack.isNotEmpty;
    final boss = live.boss != null, throwing = live.throwing, rest = live.throwRest;
    final msg = live.standBack == 'other'
        ? 'This class is already being hosted on another device.'
        : live.standBack == 'taken'
            ? 'Another device took over hosting this class.'
            : net == 'bad'
                ? 'Can’t reach the live server. Check this phone’s internet connection. Players can still tap "Play on my own", and you can add their scores by hand below.'
                : '';
    final title = switch (ph) {
      'lobby' => 'Lobby',
      'count' => boss ? 'Boss fight starts in' : 'Round $round starts in',
      'play' => boss ? 'Boss fight' : 'Round $round',
      _ => boss ? 'Boss fight results' : 'Round $round results',
    };
    final byArrival = [...list]..sort((a, b) => a.joined.compareTo(b.joined));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900))),
            _Pill(
              text: net == 'ok' ? 'LIVE' : (net == 'bad' ? 'OFFLINE' : 'CONNECTING'),
              color: net == 'ok' ? Palette.mint : (net == 'bad' ? Palette.rasp : Palette.saffron),
              filled: net == 'ok',
            ),
          ],
        ),
        if (msg.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(msg, style: const TextStyle(color: Palette.saffron, fontSize: 13))),
        if (boss) _bossBox(ph, throwing, list),
        if (ph == 'lobby')
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('${list.length}', style: const TextStyle(color: Palette.mint, fontSize: 56, fontWeight: FontWeight.w900, height: 1.1)),
                const SizedBox(width: 10),
                Flexible(child: Text('${list.length == 1 ? 'player' : 'players'} in the lobby', style: const TextStyle(fontSize: 16))),
              ],
            ),
          ),
        if (ph == 'count')
          Semantics(
            liveRegion: true,
            label: 'Starting in ${live.count}',
            child: ExcludeSemantics(
              child: Text('${live.count}', style: const TextStyle(color: Palette.mint, fontSize: 110, fontWeight: FontWeight.w900, height: 1.05)),
            ),
          ),
        if (ph == 'play')
          Text(clockText(live.secondsLeft),
              style: const TextStyle(
                  color: Palette.mint, fontSize: 80, fontWeight: FontWeight.w900, height: 1.1, fontFeatures: [FontFeature.tabularFigures()])),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if ((ph == 'lobby' || ph == 'done') && !standing)
              FilledButton(
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16)),
                onPressed: live.active && list.isNotEmpty ? () => setState(live.startRound) : null,
                child: Text(ph == 'done' ? 'NEXT ROUND' : 'START ROUND'),
              ),
            if ((ph == 'lobby' || ph == 'done') && !standing)
              OutlinedButton(
                onPressed: live.active && list.isNotEmpty ? () => setState(() => live.startRound(boss: true, level: _level)) : null,
                child: Text(ph == 'done' ? 'BOSS FIGHT' : 'START BOSS FIGHT'),
              ),
            if ((ph == 'lobby' || ph == 'done') && !standing) _strength(),
            if (live.fighting && !standing) ...[
              // The teacher throws at everyone three seconds after a press, then rests.
              FilledButton(
                onPressed: rest > 0 ? null : () => setState(() => live.throwPapers(exam: false)),
                child: Text(rest > 0 ? 'POP QUIZ! ($rest)' : 'POP QUIZ!'),
              ),
              FilledButton(
                onPressed: rest > 0 ? null : () => setState(() => live.throwPapers(exam: true)),
                child: Text(rest > 0 ? 'FINAL EXAM! ($rest)' : 'FINAL EXAM!'),
              ),
            ],
            if (ph == 'play' && !standing) OutlinedButton(onPressed: () => setState(live.endRound), child: const Text('END ROUND NOW')),
            if (ph == 'done' && !standing) OutlinedButton(onPressed: () => setState(live.backToLobby), child: const Text('BACK TO LOBBY')),
            if (ph == 'done') OutlinedButton(onPressed: _copyResults, child: const Text('COPY RESULTS')),
            if (standing) FilledButton(onPressed: () => setState(live.takeOver), child: const Text('HOST HERE INSTEAD')),
          ],
        ),
        if ((ph == 'lobby' || ph == 'count') && byArrival.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              label: 'Players in the lobby. Tap a name twice to remove it.',
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in byArrival)
                    ActionChip(
                      onPressed: () => _tapName(p.id),
                      backgroundColor: _armed == p.id ? Palette.rasp : Palette.night,
                      side: BorderSide(color: _armed == p.id ? Palette.rasp : Palette.edge, width: 1.5),
                      label: Text(_armed == p.id ? 'Remove ${p.name}?' : p.name,
                          style: TextStyle(color: _armed == p.id ? Palette.night : Palette.cream, fontWeight: FontWeight.w700)),
                    ),
                ],
              ),
            ),
          ),
        if (ph == 'play' || ph == 'done')
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              children: [
                for (var i = 0; i < list.length; i++) _liveRow(i, list[i], ph),
              ],
            ),
          ),
      ],
    );
  }

  /// The teacher on the host board: the title card during the countdown, then the teacher
  /// himself, what he is shouting, and at the end the news that he has won again.
  Widget _bossBox(String ph, String throwing, List<RosterRow> list) {
    if (ph == 'count') {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.asset(bossTitle, key: const ValueKey('boss-title'), semanticLabel: 'Boss fight against $bossName'),
        ),
      );
    }
    final over = ph == 'done';
    final shout = over ? 'The teacher wins again!' : (throwing.isEmpty ? '' : bossShout(throwing));
    final best = over && list.isNotEmpty && list.first.score > 0 ? ' Top of the class: ${list.first.name} with ${list.first.score}.' : '';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Image.asset(over ? bossTaunt : bossPose(throwing),
              key: const ValueKey('teacher'), height: 150, fit: BoxFit.fitHeight, gaplessPlayback: true, filterQuality: FilterQuality.medium, semanticLabel: 'The teacher'),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (shout.isNotEmpty)
                  Semantics(
                    liveRegion: true,
                    child: Text(shout, style: const TextStyle(color: Palette.saffron, fontSize: 26, fontWeight: FontWeight.w900, height: 1)),
                  ),
                const SizedBox(height: 6),
                Text('BOSS: ${bossName.toUpperCase()}', style: const TextStyle(color: Palette.rasp, fontSize: 15, fontWeight: FontWeight.w900, letterSpacing: 0.6)),
                const SizedBox(height: 6),
                Text(over ? 'Nobody beats him.$best' : 'He cannot be beaten. Dodge his papers and top the class.', style: const TextStyle(color: Palette.dim, fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// How many papers the teacher throws.
  Widget _strength() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Flexible(child: Text('Boss strength', overflow: TextOverflow.ellipsis, style: TextStyle(color: Palette.dim, fontSize: 13))),
        const SizedBox(width: 8),
        DropdownButton<int>(
          value: _level,
          dropdownColor: Palette.board,
          underline: const SizedBox.shrink(),
          items: const [
            DropdownMenuItem(value: 0, child: Text('Easy')),
            DropdownMenuItem(value: 1, child: Text('Normal')),
            DropdownMenuItem(value: 2, child: Text('Hard')),
          ],
          onChanged: (v) {
            setState(() => _level = v ?? 1);
            Store.setText('boss', '$_level');
          },
        ),
      ],
    );
  }

  Widget _liveRow(int index, RosterRow p, String ph) {
    final top = index < 3 && p.score > 0;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Palette.edge))),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Text('${index + 1}', style: TextStyle(color: top ? Palette.saffron : Palette.cream, fontSize: 18, fontWeight: FontWeight.w900)),
          ),
          Expanded(child: Text(p.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
          Text('${p.score}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, fontFeatures: [FontFeature.tabularFigures()])),
          const SizedBox(width: 10),
          SizedBox(
            width: 68,
            child: Text(p.finished ? 'Finished' : (ph == 'play' ? 'Playing' : 'No score'),
                textAlign: TextAlign.right, style: TextStyle(color: p.finished ? Palette.mint : Palette.dim, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _addForm() {
    return Form(
      key: _formKey,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: TextFormField(
              controller: _name,
              focusNode: _nameFocus,
              maxLength: 16,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Name', counterText: ''),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Name?' : null,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: TextFormField(
              controller: _score,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)],
              decoration: const InputDecoration(labelText: 'Score'),
              validator: (v) => (v ?? '').isEmpty ? 'Score?' : null,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: TextFormField(
              controller: _check,
              maxLength: 3,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Check', counterText: ''),
              onFieldSubmitted: (_) => _addResult(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(int index, ClassResult r) {
    final ok = _board.verified(r);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Palette.edge))),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Text('${index + 1}', style: TextStyle(color: index < 3 ? Palette.saffron : Palette.cream, fontSize: 18, fontWeight: FontWeight.w900)),
          ),
          Expanded(child: Text(r.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
          Text('${r.score}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(width: 10),
          _Pill(text: ok ? 'CHECKED' : (r.check.isEmpty ? 'NO CODE' : 'NO MATCH'), color: ok ? Palette.mint : Palette.rasp, filled: ok),
          IconButton(
            onPressed: () => _change(() => _board.results.remove(r)),
            icon: const Icon(Icons.close_rounded, size: 20),
            tooltip: 'Remove ${r.name}',
          ),
        ],
      ),
    );
  }
}

/// A small rounded tag: filled when all is well, outlined when something needs a look.
class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color, required this.filled});
  final String text;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: filled ? color : null,
        border: filled ? null : Border.all(color: color, width: 1.5),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(text, style: TextStyle(color: filled ? Palette.night : color, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(text, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)));
}

/// Draws a QR code: dark squares on a light tile with a quiet border, as scanners expect.
class QrPainter extends CustomPainter {
  QrPainter(this.text);
  final String text;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)), Paint()..color = Palette.cream);
    final QrImage image;
    try {
      image = QrImage(QrCode(payload: QrPayload.fromString(text), errorCorrectLevel: QrErrorCorrectLevel.medium));
    } catch (_) {
      return; // The link is too long to encode: leave the tile blank.
    }
    final n = image.moduleCount;
    final module = (size.shortestSide / (n + 6)).floorToDouble();
    final left = ((size.width - module * n) / 2).floorToDouble(), top = ((size.height - module * n) / 2).floorToDouble();
    final ink = Paint()
      ..color = Palette.night
      ..isAntiAlias = false;
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (image.isDark(r, c)) canvas.drawRect(Rect.fromLTWH(left + c * module, top + r * module, module, module), ink);
      }
    }
  }

  @override
  bool shouldRepaint(covariant QrPainter oldDelegate) => oldDelegate.text != text;
}
