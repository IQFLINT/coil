// A player's side of a live class: wait in the lobby, start with everyone else,
// and report the score without anyone typing it. Pure Dart, so it can be unit tested.
import 'dart:math' as math;

import 'net.dart';
import 'protocol.dart';

/// One line of the short ranking a player sees after a round.
class TopRow {
  const TopRow(this.place, this.name, this.score, this.me);
  final int place;
  final String name;
  final int score;
  final bool me;
}

/// What the lobby card or the result card should say right now.
class PlayerView {
  const PlayerView({
    required this.result,
    this.head = '',
    this.text = '',
    this.names = const [],
    this.count = 0,
    this.solo = false,
    this.top = const [],
    this.boss = false,
    this.hits = 0,
  });

  /// True for the result card after a round, false for the lobby card.
  final bool result;
  final String head;
  final String text;

  /// Everyone in the lobby, best placed first.
  final List<String> names;

  /// The countdown number, or 0 when no countdown is running.
  final int count;

  /// True when the class cannot be reached and a round alone should be offered.
  final bool solo;
  final List<TopRow> top;

  /// True for the countdown to a boss fight and for the result of one.
  final bool boss;

  /// Boss fight result: how many of the teacher's papers hit this player.
  final int hits;
}

/// A throw whose papers should leave the teacher's hand now.
class BossDue {
  const BossDue(this.exam, this.papers, this.lands);

  /// True for a final exam, false for a quiz.
  final bool exam;

  /// How many papers he throws.
  final int papers;

  /// Seconds until they land.
  final double lands;
}

class LivePlayer {
  LivePlayer({
    required this.id,
    required this.name,
    required this.code,
    LinkOpener open = openLiveNet,
    int Function()? clock,
    math.Random? random,
  })  : _open = open,
        _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
        _random = random ?? math.Random();

  final String id;
  final String name;
  final String code;
  final LinkOpener _open;
  final int Function() _clock;
  final math.Random _random;

  /// Called when a round starts: the round number and the seconds left on its clock.
  void Function(int round, double secondsLeft)? onStart;

  /// Called after the host removed this player. The connection is already closed.
  void Function()? onKicked;

  LiveLink? _net;
  RoomState? _st;
  int _stAt = 0, _since = 0, _sentAt = 0, _sentScore = -1;
  int? _off;
  ({String id, int since})? _host;

  bool get on => _net != null;

  /// True while a live round is running on this phone.
  bool playing = false;

  /// The score so far. The screen keeps it up to date while a round runs.
  int score = 0;

  /// The round this phone last played.
  int round = 0;

  /// Set once this phone's round is over: the round and the final score.
  ({int round, int score})? fin;

  /// True when the round this phone is playing, or has just played, is a boss fight.
  bool bossFight = false;

  /// Boss fight: how many papers hit this player. Set when the round is over.
  int hits = 0;
  final Set<String> _thrown = {};

  int get _now => _clock();
  int get _hostNow => _now + (_off ?? 0);
  bool get _fresh => _st != null && _now - _stAt < 15000;

  /// Where the room is right now by the host's clock: 'none', 'lobby', 'count', 'play' or 'done'.
  String get phase {
    final s = _st;
    if (s == null) return 'none';
    if (s.phase == 'lobby') return 'lobby';
    final n = _hostNow;
    return n < s.t0 ? 'count' : (n < s.t0 + s.dur * 1000 ? 'play' : 'done');
  }

  int get _myRow => _st?.rows.indexWhere((r) => r.id == id) ?? -1;

  /// True once the host's ranking shows this phone's final score.
  bool get acked {
    final s = _st, f = fin, i = _myRow;
    return s != null && f != null && i >= 0 && s.round == f.round && s.rows[i].finished && s.rows[i].score >= f.score;
  }

  void join() {
    if (on) return;
    _st = null;
    _stAt = 0;
    _host = null;
    _off = null;
    round = 0;
    fin = null;
    playing = false;
    score = 0;
    _since = _now;
    _net = _open([roomDown(code)], _onMessage, (_) {});
    _sendMe();
  }

  void leave() {
    final net = _net;
    if (net == null) return;
    net.send(roomUp(code), 'me', {'id': id, 'bye': 1});
    net.close();
    _net = null;
    _st = null;
    fin = null;
    playing = false;
  }

  void wake() => _net?.wake();

  void _sendMe() {
    final net = _net;
    if (net == null) return;
    final f = fin;
    final s = playing ? score : (f?.score ?? 0);
    _sentAt = _now;
    _sentScore = s;
    net.send(roomUp(code), 'me', {'id': id, 'n': name, 'r': playing ? round : (f?.round ?? 0), 's': s, 'f': !playing && f != null ? 1 : 0});
  }

  void _onMessage(String room, String event, Map<String, dynamic> payload) {
    if (!on || event != 'st') return;
    final s = RoomState.parse(payload);
    if (s == null) return;
    final now = _now, host = _host;
    // Stay with the host we know unless it has gone quiet or a newer host board has taken over.
    if (host != null && s.hostId != host.id && now - _stAt < 12000 && !(s.hostSince > host.since)) return;
    if (host == null || host.id != s.hostId) {
      _host = (id: s.hostId, since: s.hostSince);
      _off = null;
    }
    final o = s.now - now, off = _off;
    _off = off == null ? o : math.max(off, o); // the quickest message gives the best clock estimate
    _st = s;
    _stAt = now;
    if (s.kicked.contains(id)) {
      leave();
      onKicked?.call();
      return;
    }
    tick();
  }

  /// Call often (every frame is fine) while in a live class.
  void tick() {
    if (!on) return;
    final s = _st, ph = phase, ok = _fresh, now = _now;
    if (s != null && ok && ph == 'play' && round != s.round) {
      final left = (s.t0 + s.dur * 1000 - _hostNow) / 1000;
      if (left >= liveLateJoinSeconds) {
        round = s.round;
        fin = null;
        playing = true;
        score = 0;
        bossFight = s.boss != null;
        hits = 0;
        _thrown.clear();
        _sentScore = -1;
        _sentAt = now - (_random.nextDouble() * 4000).round(); // first report lands at a random moment
        onStart?.call(round, math.min(liveRoundSeconds.toDouble(), left));
        return;
      }
    }
    if (playing) {
      if (now - _sentAt > (score != _sentScore ? 4000 : 8000)) _sendMe();
      return;
    }
    final f = fin;
    if (f != null && s != null && ok && (s.round != f.round || ph == 'lobby')) fin = null;
    if (now - _sentAt > (fin != null && !acked ? 3000 : 8000)) {
      _sendMe();
      if (fin != null) _sentAt += (_random.nextDouble() * 1500).round();
    }
  }

  /// The round clock, pulled back so that everyone stops together. Pass the phone's own clock.
  double clampTime(double timeLeft) {
    final s = _st;
    if (!playing || s == null) return timeLeft;
    var t = timeLeft;
    if (s.round == round) t = math.min(t, math.max(0, (s.t0 + s.dur * 1000 - _hostNow) / 1000));
    if (_fresh && (s.round != round || phase == 'lobby')) t = 0; // the host moved on
    return t;
  }

  /// Boss fight: the throws that are due. Every phone works them out from the host's clock, so the
  /// papers fly everywhere at the same moment. Each throw is handed out once.
  List<BossDue> takeThrows() {
    final s = _st, b = s?.boss;
    if (!playing || s == null || b == null || s.round != round) return const [];
    final n = _hostNow, end = s.t0 + s.dur * 1000, due = <BossDue>[];
    for (final t in bossThrows(s.t0, b)) {
      if (_thrown.contains(t.id) || t.at > end - 1000 || n < t.at - bossWarnMs) continue;
      _thrown.add(t.id);
      if (n > t.at + 1500) continue; // missed while the app was in the background: no late surprise
      due.add(BossDue(t.exam, (t.exam ? bossExamPapers : bossQuizPapers)[b.level], math.max(0.4, (t.at - n) / 1000)));
    }
    return due;
  }

  /// The round on this phone is over. The score goes out within a couple of seconds, not all phones at once.
  /// After a boss fight, [hits] is how many papers hit the player.
  void finish(int finalScore, {int hits = 0}) {
    if (!playing) return;
    playing = false;
    this.hits = hits;
    score = finalScore;
    fin = (round: round, score: finalScore);
    _sentAt = _now - 3000 + (_random.nextDouble() * 2500).round();
  }

  PlayerView view() {
    final s = _st, ph = phase, ok = _fresh, me = _myRow, n = s?.rows.length ?? 0;
    if (fin != null && !playing) {
      if (s == null || !ok) return PlayerView(result: true, text: 'Waiting for the host.', boss: bossFight, hits: hits);
      if (!acked) return PlayerView(result: true, text: 'Sending your score to the host.', boss: bossFight, hits: hits);
      final place = s.phase == 'done' ? 'You came ${ordinal(me + 1)} of $n. ' : '';
      return PlayerView(
        result: true,
        boss: bossFight,
        hits: hits,
        text: bossFight
            ? '$place${bossHitsText(hits)} Nobody beats the teacher.'
            : (s.phase == 'done' ? '${place}Stay here for the next round.' : 'Score sent. The results are coming in.'),
        top: [
          for (var i = 0; i < math.min(3, n); i++) TopRow(i + 1, s.rows[i].name, s.rows[i].score, i == me),
          if (me >= 3) TopRow(me + 1, s.rows[me].name, s.rows[me].score, true),
        ],
      );
    }
    if (s != null && ok && ph == 'count') {
      return PlayerView(result: false, head: 'Get ready', count: math.max(1, ((s.t0 - _hostNow) / 1000).ceil()), boss: s.boss != null);
    }
    if (s == null || !ok) {
      final solo = _now - math.max(_since, _stAt) > 8000;
      if (_net?.status == 'live') {
        return PlayerView(result: false, head: 'Almost there', text: 'Waiting for the host to open the host board.', solo: solo);
      }
      return PlayerView(
        result: false,
        head: 'Joining',
        text: solo ? 'This is taking a while. Check your internet, or play on your own.' : 'Connecting to your class.',
        solo: solo,
      );
    }
    if (ph == 'lobby' && me < 0) {
      return PlayerView(
        result: false,
        head: 'Joining',
        text: n >= liveMaxPlayers ? 'This class is full. It takes $liveMaxPlayers players.' : 'Joining the lobby.',
      );
    }
    if (ph == 'lobby') {
      return PlayerView(
        result: false,
        head: 'You’re in',
        text: '${n == 1 ? '1 player' : '$n players'} in the lobby. The round starts when the host presses start.',
        names: [for (final r in s.rows) r.name],
      );
    }
    if (ph == 'play') return const PlayerView(result: false, head: 'Round in progress', text: 'You will join the next round.');
    return const PlayerView(result: false, head: 'You’re in', text: 'The next round starts when the host is ready.');
  }
}
