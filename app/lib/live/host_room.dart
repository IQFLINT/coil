// The host's side of a live class: the lobby, the shared start and the ranking.
// Pure Dart, so it can be unit tested.
import 'dart:math' as math;

import '../game/engine.dart';
import 'net.dart';
import 'protocol.dart';

/// What the host knows about one player.
class HostPlayer {
  HostPlayer({required this.name, this.score = 0, this.finished = false, this.round = 0, this.joined = 0, this.seen = 0});

  String name;
  int score;
  bool finished;

  /// The round the score belongs to.
  int round;

  /// When the player first appeared, and when they were last heard from.
  int joined;
  int seen;

  Map<String, Object> toJson() => {'n': name, 's': score, 'f': finished ? 1 : 0, 'r': round, 'j': joined};

  factory HostPlayer.fromJson(Map<String, dynamic> j) => HostPlayer(
        name: '${j['n'] ?? ''}',
        score: cleanScore(j['s']),
        finished: j['f'] == 1,
        round: (j['r'] as num?)?.toInt() ?? 0,
        joined: (j['j'] as num?)?.toInt() ?? 0,
      );
}

/// A boss fight: how strong the teacher is (0 easy, 1 normal, 2 hard) and the throws the host
/// asked for, as times on the host's clock.
class HostBoss {
  HostBoss({this.level = 1, List<int>? quiz, List<int>? exam})
      : quiz = quiz ?? [],
        exam = exam ?? [];

  final int level;
  final List<int> quiz;
  final List<int> exam;

  BossInfo get info => BossInfo(level: level, quiz: quiz, exam: exam);

  Map<String, Object> toJson() => info.toJson();

  static HostBoss? fromJson(Object? json) {
    final b = BossInfo.parse(json);
    return b == null ? null : HostBoss(level: b.level, quiz: [...b.quiz], exam: [...b.exam]);
  }
}

/// The part of a room that is saved on the phone, so a restart mid-class loses nothing.
class HostRoom {
  HostRoom({String? hostId, this.hostSince = 0, this.round = 0, this.t0 = 0, this.dur = liveRoundSeconds, this.inLobby = true})
      : hostId = hostId ?? randomId();

  final String hostId;

  /// When this board started hosting. The newest board wins when two host the same code.
  int hostSince;
  int round;
  int t0;
  int dur;
  bool inLobby;

  /// Set when the round is a boss fight.
  HostBoss? boss;
  final Map<String, HostPlayer> players = {};
  final List<String> kicked = [];

  Map<String, Object> toJson() => {
        'hid': hostId,
        'hs': hostSince,
        'r': round,
        't0': t0,
        'dur': dur,
        'on': inLobby ? 'lobby' : 'round',
        'P': {for (final e in players.entries) e.key: e.value.toJson()},
        'K': kicked,
        if (boss != null) 'boss': boss!.toJson(),
      };

  /// A fresh room when the saved text is missing or damaged.
  static HostRoom fromJson(Object? json, {required int now}) {
    try {
      final j = json as Map<String, dynamic>;
      final hid = j['hid'];
      if (!validId(hid)) return HostRoom();
      final room = HostRoom(
        hostId: hid as String,
        hostSince: (j['hs'] as num?)?.toInt() ?? 0,
        round: (j['r'] as num?)?.toInt() ?? 0,
        t0: (j['t0'] as num?)?.toInt() ?? 0,
        dur: (j['dur'] as num?)?.toInt() ?? liveRoundSeconds,
        inLobby: j['on'] != 'round',
      );
      (j['P'] as Map<String, dynamic>? ?? const {}).forEach((id, p) {
        if (validId(id)) room.players[id] = HostPlayer.fromJson(p as Map<String, dynamic>);
      });
      room.kicked.addAll([for (final id in (j['K'] as List? ?? const [])) '$id']);
      room.boss = HostBoss.fromJson(j['boss']);
      // A round left over from another day: start again from an empty lobby.
      if (!room.inLobby && now > room.t0 + room.dur * 1000 + 30 * 60000) {
        room.inLobby = true;
        room.players.clear();
      }
      return room;
    } catch (_) {
      return HostRoom();
    }
  }
}

/// One line of the host's list.
class RosterRow {
  const RosterRow(this.id, this.name, this.score, this.finished, this.joined);
  final String id;
  final String name;
  final int score;
  final bool finished;
  final int joined;
}

class LiveHost {
  LiveHost({
    required this.code,
    HostRoom? room,
    LinkOpener open = openLiveNet,
    int Function()? clock,
    this.onSave,
  })  : room = room ?? HostRoom(),
        _open = open,
        _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final String code;
  final HostRoom room;
  final LinkOpener _open;
  final int Function() _clock;

  /// Called when the room changed and should be written to the phone.
  final void Function()? onSave;

  LiveLink? _net;

  /// True while this board runs the room. A new board first listens for another host.
  bool active = false;

  /// '' normally, 'other' when another device already hosts this code, 'taken' when one took over.
  String standBack = '';

  int _liveAt = 0, _downAt = 0, _other = 0, _lastSend = 0, _saved = 0;
  bool _bump = false, _dirty = false;
  String _lastPhase = '';

  int get _now => _clock();
  bool get isOpen => _net != null;
  bool get _live => _net?.status == 'live';

  /// 'ok', 'wait' (still connecting) or 'bad' (no connection for ten seconds).
  String get netState => _live ? 'ok' : (_now - _downAt > 10000 ? 'bad' : 'wait');

  /// 'lobby', 'count', 'play' or 'done'. Play runs a little past the clock so the last scores can arrive.
  String get phase {
    if (room.inLobby) return 'lobby';
    final n = _now;
    return n < room.t0 ? 'count' : (n < room.t0 + room.dur * 1000 + liveGraceMs ? 'play' : 'done');
  }

  /// The countdown number, or 0 when no countdown is running.
  int get count => phase == 'count' ? math.max(1, ((room.t0 - _now) / 1000).ceil()) : 0;

  /// Seconds left in the round while it is being played.
  double get secondsLeft => math.max(0, (room.t0 + room.dur * 1000 - _now) / 1000);

  /// Everyone in the room, highest score first, earlier arrivals first on a tie.
  List<RosterRow> roster() {
    final lobby = room.inLobby;
    final list = [
      for (final e in room.players.entries)
        RosterRow(e.key, e.value.name, lobby ? 0 : e.value.score, !lobby && e.value.finished, e.value.joined),
    ];
    list.sort((a, b) => a.score != b.score ? b.score.compareTo(a.score) : a.joined.compareTo(b.joined));
    return list;
  }

  /// The boss fight on screen, or null in an ordinary round and in the lobby.
  HostBoss? get boss => room.inLobby ? null : room.boss;

  /// True while a boss fight is being played and its clock is still running.
  bool get fighting => boss != null && phase == 'play' && _now < room.t0 + room.dur * 1000;

  /// What the teacher is doing right now: '' (walking), 'q' (throwing a quiz) or 'e' (a final exam).
  String get throwing {
    final b = boss;
    if (b == null || !fighting) return '';
    final now = _now, end = room.t0 + room.dur * 1000;
    var kind = '';
    for (final t in bossThrows(room.t0, b.info)) {
      if (now >= t.at - bossWarnMs && now < t.at + 1800 && t.at <= end - 1000 && kind != 'e') kind = t.exam ? 'e' : 'q';
    }
    return kind;
  }

  int get _throwAgainAt {
    final b = boss;
    var at = 0;
    if (b == null) return at;
    for (final t in b.quiz) {
      at = math.max(at, t - bossLeadMs + bossRestMs);
    }
    for (final t in b.exam) {
      at = math.max(at, t - bossLeadMs + bossExamRestMs);
    }
    return at;
  }

  /// Seconds until the host may ask for another throw, or 0 when he is ready.
  int get throwRest => fighting ? math.max(0, ((_throwAgainAt - _now) / 1000).ceil()) : 0;

  /// Makes the teacher throw at everyone, three seconds from now. Does nothing while he rests.
  bool throwPapers({required bool exam}) {
    final b = boss;
    if (b == null || !fighting || _now < _throwAgainAt) return false;
    final list = exam ? b.exam : b.quiz;
    list.add(_now + bossLeadMs);
    if (list.length > 8) list.removeAt(0);
    _changed();
    return true;
  }

  /// The room as plain text, ready to paste into a message.
  String resultsText() {
    final rows = roster();
    return ['Coil class, round ${room.round}${boss != null ? ' (boss fight)' : ''}', for (var i = 0; i < rows.length; i++) '${i + 1}. ${rows[i].name}: ${rows[i].score}'].join('\n');
  }

  void open() {
    if (isOpen) return;
    active = false;
    standBack = '';
    _liveAt = 0;
    _other = 0;
    _downAt = _now;
    _lastSend = 0;
    _net = _open([roomDown(code), roomUp(code)], _onMessage, (status) {
      if (status != 'live') {
        _downAt = _now;
        return;
      }
      _liveAt = _now;
      if (!active) _net?.send(roomDown(code), 'hq', {'h': room.hostId}); // is anyone already hosting this room?
    });
    tick();
  }

  void close() {
    final net = _net;
    if (net == null) return;
    net.close();
    _net = null;
    onSave?.call();
  }

  void wake() => _net?.wake();

  void _sendState() {
    final net = _net;
    if (net == null) return;
    _lastSend = _now;
    _bump = false;
    final rows = roster();
    final kicked = room.kicked;
    final b = boss;
    List<int> last(List<int> l, int n) => l.length > n ? l.sublist(l.length - n) : l;
    net.send(
      roomDown(code),
      'st',
      RoomState(
        hostId: room.hostId,
        hostSince: room.hostSince,
        now: _now,
        phase: phase,
        round: room.round,
        t0: room.t0,
        dur: room.dur,
        rows: [for (final p in rows.take(liveMaxPlayers)) RoomRow(p.id, p.name, p.score, p.finished)],
        kicked: kicked.length > 30 ? kicked.sublist(kicked.length - 30) : kicked,
        boss: b == null ? null : BossInfo(level: b.level, quiz: last(b.quiz, 4), exam: last(b.exam, 3)),
      ).toJson(),
    );
  }

  void _onMessage(String topic, String event, Map<String, dynamic> p) {
    final now = _now;
    if (event == 'hq') {
      if (p['h'] != room.hostId && active) _bump = true; // a new host board asks who is hosting: answer at once
      return;
    }
    if (event == 'st') {
      // Another host board is talking in this room.
      final h = p['h'];
      if (h is! String || h.isEmpty || h == room.hostId) return;
      _other = now;
      if (!active) {
        if (standBack.isEmpty) standBack = 'other';
      } else if (((p['hs'] as num?)?.toInt() ?? 0) > room.hostSince) {
        active = false;
        standBack = 'taken';
      }
      return;
    }
    final id = p['id'];
    if (event != 'me' || !validId(id) || room.kicked.contains(id)) return;
    id as String;
    if (p['bye'] != null && p['bye'] != 0) {
      if (room.inLobby && room.players.remove(id) != null) _dirty = true;
      return;
    }
    final name = cleanName('${p['n'] ?? ''}');
    if (name.isEmpty) return;
    var pl = room.players[id];
    if (pl == null) {
      if (room.players.length >= liveMaxPlayers) return;
      pl = room.players[id] = HostPlayer(name: name, joined: now);
      _bump = true;
    }
    pl.name = name;
    pl.seen = now;
    final r = p['r'];
    if (!room.inLobby && r is num && r.toInt() == room.round && now >= room.t0 - 500) {
      if (pl.round != room.round) {
        pl.round = room.round;
        pl.score = 0;
        pl.finished = false;
      }
      pl.score = math.max(pl.score, cleanScore(p['s']));
      final f = p['f'];
      if (f != null && f != 0 && f != false && !pl.finished) {
        pl.finished = true;
        _bump = true;
      }
    }
    _dirty = true;
  }

  void _changed() {
    onSave?.call();
    if (active) _sendState();
    tick();
  }

  /// Starts the countdown. Every phone starts when it reaches zero.
  /// With [boss], the round is a boss fight at that strength: 0 easy, 1 normal, 2 hard.
  void startRound({bool boss = false, int level = 1}) {
    room.round++;
    room.inLobby = false;
    room.boss = boss ? HostBoss(level: level == 0 || level == 2 ? level : 1) : null;
    room.t0 = _now + liveCountSeconds * 1000;
    room.dur = liveRoundSeconds;
    for (final p in room.players.values) {
      p.score = 0;
      p.finished = false;
      p.round = room.round;
    }
    _changed();
  }

  /// Stops the round on every phone now.
  void endRound() {
    if (room.inLobby) return;
    room.t0 = _now - room.dur * 1000;
    _changed();
  }

  void backToLobby() {
    room.inLobby = true;
    _changed();
  }

  /// Host here even though another device hosts this code. The other board stands back.
  void takeOver() {
    standBack = '';
    active = true;
    room.hostSince = _now;
    onSave?.call();
    _sendState();
    tick();
  }

  /// Removes a player and keeps them out.
  void kick(String id) {
    if (room.players.remove(id) == null) return;
    room.kicked.add(id);
    _bump = true;
    onSave?.call();
  }

  /// Call about four times a second while the host board is open.
  void tick() {
    if (!isOpen) return;
    final now = _now, ph = phase, live = _live;
    if (standBack.isNotEmpty && now - _other > 12000) {
      standBack = ''; // the other host board went away
      _liveAt = now;
    }
    if (!active && standBack.isEmpty && live && now - _liveAt > 2500) {
      active = true;
      if (room.hostSince == 0) room.hostSince = now;
      _bump = true;
      onSave?.call();
    }
    if (ph != _lastPhase) {
      _lastPhase = ph; // tell everyone soon, so the final ranking reaches the phones right after time is up
      _bump = true;
    }
    final every = ph == 'count' ? 1000 : (ph == 'play' ? (boss != null ? 3000 : 4000) : 5000);
    if (active && (now - _lastSend >= every || (_bump && now - _lastSend >= 1500))) _sendState();
    if (ph == 'lobby' && live && now - _liveAt > 20000) {
      // People who closed the game without saying goodbye leave the lobby after twenty quiet seconds.
      final before = room.players.length;
      room.players.removeWhere((_, p) => now - p.seen > 20000);
      if (room.players.length != before) _dirty = true;
    }
    if (_dirty && now - _saved > 2000) {
      _dirty = false;
      _saved = now;
      onSave?.call();
    }
  }
}
