// The messages of a live class. Pure Dart, shared by the player and the host side.
//
// Messages travel through a Supabase Realtime room and nothing is stored on a server.
// The host sends the room's state to everyone ("st"). Each player sends a name and a
// score to the host only ("me"). The website speaks the same language, so people on
// the app and people on the website can sit in the same lobby.
import 'dart:math' as math;

import '../game/engine.dart';

/// Where the live rooms are. The key is a public one: it can only pass messages along.
class LiveConfig {
  const LiveConfig({required this.url, required this.key});
  final String url;
  final String key;
}

const LiveConfig defaultLive = LiveConfig(
  url: 'https://ystjkyjuwmsbjthrspwg.supabase.co/realtime/v1',
  key: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InlzdGpreWp1d21zYmp0aHJzcHdnIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTY2NjQzMjcsImV4cCI6MjExMjI0MDMyN30.SL6ARjcXRJ7Sams7FOOGOu51t624eLmRAi7SB6MzJCQ',
);

/// Seconds in a round and in the countdown before it.
const int liveRoundSeconds = 120;
const int liveCountSeconds = 5;

/// How long the host waits for the last scores after the clock runs out, in milliseconds.
const int liveGraceMs = 4000;

/// The most players one room takes.
const int liveMaxPlayers = 60;

/// A player needs at least this many seconds left to join a round that is already running.
const double liveLateJoinSeconds = 15;

String roomDown(String code) => 'coil1-$code';
String roomUp(String code) => 'coil1-$code-h';

final RegExp _idShape = RegExp(r'^[A-Z0-9]{8}$');
bool validId(Object? id) => id is String && _idShape.hasMatch(id);

String randomId([math.Random? random]) {
  final r = random ?? math.Random();
  return [for (var i = 0; i < 8; i++) codeAlphabet[r.nextInt(32)]].join();
}

/// Every phone in a round starts from this seed, so everyone gets the same board.
int liveSeed(String code, int round) => fnv1a('coil-class-$code-$round');

// ---- boss fight ----
// The teacher stands above the board and cannot be beaten. He throws quiz papers at set moments
// of the round, final exams near the end, and more whenever the host presses a button.

const String bossName = 'Asst. Lec Zakariya';

/// When he throws on his own, in seconds into the round.
const List<int> bossQuizAt = [10, 24, 38, 52, 66, 80];
const List<int> bossExamAt = [94, 103, 112];

/// How many papers a throw has, by strength: easy, normal, hard.
const List<int> bossQuizPapers = [4, 6, 8];
const List<int> bossExamPapers = [8, 11, 14];

/// A paper is in the air this long, in milliseconds.
const int bossWarnMs = 1400;

/// A throw the host asks for lands this much later, and then he rests before the next one.
const int bossLeadMs = 3000;
const int bossRestMs = 8000;
const int bossExamRestMs = 14000;

/// The exam grade by the number of papers that hit a player. Five or more is an F.
const List<String> bossGrades = ['A+', 'A', 'B', 'C', 'D', 'F'];
String bossGrade(int hits) => bossGrades[math.min(math.max(hits, 0), bossGrades.length - 1)];
bool bossFailed(int hits) => hits >= bossGrades.length - 1;
String bossHitsText(int hits) => hits <= 0 ? 'No paper touched you.' : (hits == 1 ? 'One paper hit you.' : '$hits papers hit you.');

/// The boss fight part of a room's state: the strength, and the throws the host asked for (host clock, ms).
class BossInfo {
  const BossInfo({this.level = 1, this.quiz = const [], this.exam = const []});

  /// 0 easy, 1 normal, 2 hard.
  final int level;
  final List<int> quiz;
  final List<int> exam;

  Map<String, Object> toJson() => {'l': level, 'a': quiz, 'e': exam};

  static BossInfo? parse(Object? b) {
    if (b is! Map) return null;
    final l = b['l'];
    List<int> times(Object? v) => [
          if (v is List)
            for (final t in v)
              if (t is num && t.isFinite) t.toInt()
        ];
    return BossInfo(level: l == 0 || l == 2 ? l as int : 1, quiz: times(b['a']), exam: times(b['e']));
  }
}

/// One throw: when its papers land (host clock, ms) and whether it is a final exam.
class BossThrow {
  const BossThrow(this.at, this.exam);
  final int at;
  final bool exam;
  String get id => '${exam ? 'e' : 'q'}$at';
}

/// Every throw of a round that starts at [t0]: the ones he makes on his own and the ones the host asked for.
List<BossThrow> bossThrows(int t0, BossInfo b) => [
      for (final s in bossQuizAt) BossThrow(t0 + s * 1000, false),
      for (final s in bossExamAt) BossThrow(t0 + s * 1000, true),
      for (final t in b.quiz) BossThrow(t, false),
      for (final t in b.exam) BossThrow(t, true),
    ];

int _int(Object? v) => v is num && v.isFinite ? v.toInt() : (v is String ? (num.tryParse(v)?.toInt() ?? 0) : 0);

/// One line of the room: who, their score, and whether their round is over.
class RoomRow {
  const RoomRow(this.id, this.name, this.score, this.finished);
  final String id;
  final String name;
  final int score;
  final bool finished;

  List<Object> toJson() => [id, name, score, finished ? 1 : 0];
}

/// What the host tells everyone: the phase, the round clock and the ranked players.
class RoomState {
  const RoomState({
    required this.hostId,
    required this.hostSince,
    required this.now,
    required this.phase,
    required this.round,
    required this.t0,
    required this.dur,
    required this.rows,
    required this.kicked,
    this.boss,
  });

  final String hostId;
  final int hostSince;

  /// The host's clock when the message left, in milliseconds.
  final int now;

  /// 'lobby', 'count', 'play' or 'done', as the host saw it when the message left.
  final String phase;
  final int round;

  /// When the round starts, on the host's clock.
  final int t0;

  /// Length of the round in seconds.
  final int dur;
  final List<RoomRow> rows;
  final List<String> kicked;

  /// Set while the round is a boss fight.
  final BossInfo? boss;

  Map<String, Object> toJson() => {
        'h': hostId,
        'hs': hostSince,
        'now': now,
        'ph': phase,
        'r': round,
        't0': t0,
        'dur': dur,
        'ps': [for (final r in rows) r.toJson()],
        'k': kicked,
        if (boss != null) 'b': boss!.toJson(),
      };

  /// Null when the message is not a room state.
  static RoomState? parse(Object? payload) {
    if (payload is! Map) return null;
    final h = payload['h'], ps = payload['ps'];
    if (h is! String || h.isEmpty || ps is! List) return null;
    final rows = <RoomRow>[];
    for (final p in ps) {
      if (p is! List || p.length < 4 || p[0] is! String) continue;
      rows.add(RoomRow(p[0] as String, '${p[1]}', _int(p[2]), _int(p[3]) == 1));
    }
    final k = payload['k'];
    return RoomState(
      hostId: h,
      hostSince: _int(payload['hs']),
      now: _int(payload['now']),
      phase: '${payload['ph'] ?? ''}',
      round: _int(payload['r']),
      t0: _int(payload['t0']),
      dur: _int(payload['dur']),
      rows: rows,
      kicked: [
        if (k is List)
          for (final id in k)
            if (id is String) id
      ],
      boss: BossInfo.parse(payload['b']),
    );
  }
}

/// 1st, 2nd, 3rd, 4th, 11th, 21st.
String ordinal(int n) {
  final v = n % 100;
  if (v >= 11 && v <= 13) return '${n}th';
  return '$n${const ['th', 'st', 'nd', 'rd'][n % 10 < 4 ? n % 10 : 0]}';
}

/// Seconds as a clock: 75 becomes 1:15.
String clockText(double seconds) {
  final s = math.max(0, seconds.ceil());
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Keeps a score a whole number in a sane range, whatever arrived.
int cleanScore(Object? v) => math.max(0, math.min(999999, _int(v)));
