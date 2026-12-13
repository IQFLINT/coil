// A whole class in memory: one host board and several players pass messages through
// a stand-in for the live server, with a clock the test moves by hand.
import 'dart:convert';
import 'dart:math';

import 'package:coil_app/live/host_room.dart';
import 'package:coil_app/live/player.dart';
import 'package:coil_app/live/protocol.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_hub.dart';

class Seat {
  Seat(this.player);
  final LivePlayer player;
  int started = 0;
  double startLeft = 0;
  bool kicked = false;
}

class Room {
  Room({this.code = 'KMRT'});
  final String code;
  final hub = Hub();
  late final LiveHost host = LiveHost(code: code, open: hub.opener(), clock: () => hub.now);
  final seats = <Seat>[];
  int _n = 0;

  Seat join(String name, {int skew = 0}) {
    final id = 'PLAYER${(++_n).toString().padLeft(2, '0')}';
    final p = LivePlayer(id: id, name: name, code: code, open: hub.opener(), clock: () => hub.now + skew, random: Random(_n));
    final seat = Seat(p);
    p.onStart = (round, left) {
      seat.started = round;
      seat.startLeft = left;
    };
    p.onKicked = () => seat.kicked = true;
    seats.add(seat);
    p.join();
    hub.links.last.goLive();
    return seat;
  }

  /// Moves the clock forward in quarter-second steps, ticking everyone as the screens would.
  void run(int ms) {
    for (var t = 0; t < ms; t += 250) {
      hub.now += 250;
      host.tick();
      for (final s in seats) {
        s.player.tick();
      }
    }
  }

  void openHost() {
    host.open();
    hub.links.last.goLive();
  }
}

void main() {
  test('room names and ids match the website', () {
    expect(roomDown('COIL'), 'coil1-COIL');
    expect(roomUp('COIL'), 'coil1-COIL-h');
    expect(validId(randomId()), isTrue);
    expect(validId('abc'), isFalse);
    expect(liveSeed('COIL', 2), isNot(liveSeed('COIL', 3)));
  });

  test('a room state survives the trip over the wire', () {
    const state = RoomState(
      hostId: 'HOSTHOST',
      hostSince: 5,
      now: 99,
      phase: 'play',
      round: 2,
      t0: 50,
      dur: 120,
      rows: [RoomRow('AAAAAAAA', 'Lina', 40, true), RoomRow('BBBBBBBB', 'Omar', 10, false)],
      kicked: ['CCCCCCCC'],
    );
    final back = RoomState.parse(jsonDecode(jsonEncode(state.toJson())))!;
    expect(back.hostId, 'HOSTHOST');
    expect(back.round, 2);
    expect(back.rows.map((r) => '${r.name} ${r.score} ${r.finished}').toList(), ['Lina 40 true', 'Omar 10 false']);
    expect(back.kicked, ['CCCCCCCC']);
    expect(RoomState.parse({'ps': []}), isNull);
    expect(RoomState.parse('nonsense'), isNull);
  });

  test('places read naturally', () {
    expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 33, 101, 111].map(ordinal).toList(),
        ['1st', '2nd', '3rd', '4th', '11th', '12th', '13th', '21st', '22nd', '33rd', '101st', '111th']);
    expect(clockText(120), '2:00');
    expect(clockText(59.2), '1:00');
    expect(clockText(5), '0:05');
    expect(clockText(-3), '0:00');
  });

  test('everyone waits in the lobby, starts together and is ranked without typing anything', () {
    final room = Room()..openHost();
    room.run(3000); // a new board listens before it starts hosting
    expect(room.host.active, isTrue);

    final lina = room.join('Lina'), omar = room.join('Omar'), sawda = room.join('Sawda');
    room.run(6000);
    expect(room.host.roster().map((r) => r.name).toList(), ['Lina', 'Omar', 'Sawda']);
    expect(lina.player.view().head, 'You’re in');
    expect(lina.player.view().text, startsWith('3 players in the lobby'));
    expect(lina.player.view().names, ['Lina', 'Omar', 'Sawda']);

    room.host.startRound();
    room.run(1000);
    expect(room.host.phase, 'count');
    expect(room.host.count, 4);
    expect(omar.player.view().count, 4);
    expect(omar.player.view().head, 'Get ready');
    expect(room.seats.every((s) => s.started == 0), isTrue);

    room.run(4000);
    expect(room.seats.map((s) => s.started).toList(), [1, 1, 1]);
    expect(room.seats.every((s) => s.player.playing), isTrue);
    expect(room.seats.every((s) => s.startLeft > 119.5 && s.startLeft <= 120), isTrue);

    lina.player.score = 40;
    omar.player.score = 90;
    sawda.player.score = 10;
    room.run(10000);
    expect(room.host.phase, 'play');
    expect(room.host.roster().map((r) => '${r.name} ${r.score}').toList(), ['Omar 90', 'Lina 40', 'Sawda 10']);

    // Everyone's own clock is pulled to the host's, so all stop together.
    expect(lina.player.clampTime(200), closeTo(110, 0.01));

    lina.player.score = 120;
    room.run(110000);
    for (final s in room.seats) {
      expect(s.player.clampTime(5), 0);
      s.player.finish(s.player.score);
    }
    expect(lina.player.view().result, isTrue);
    room.run(6000);
    expect(room.host.phase, 'done');
    expect(room.host.roster().map((r) => '${r.name} ${r.score} ${r.finished}').toList(), ['Lina 120 true', 'Omar 90 true', 'Sawda 10 true']);
    expect(lina.player.acked, isTrue);
    expect(lina.player.view().text, 'You came 1st of 3. Stay here for the next round.');
    expect(sawda.player.view().text, 'You came 3rd of 3. Stay here for the next round.');
    expect(sawda.player.view().top.map((r) => '${r.place} ${r.name} ${r.me}').toList(), ['1 Lina false', '2 Omar false', '3 Sawda true']);
    expect(room.host.resultsText(), 'Coil class, round 1\n1. Lina: 120\n2. Omar: 90\n3. Sawda: 10');

    // The next round starts from zero for everyone.
    room.host.startRound();
    room.run(6000);
    expect(room.seats.map((s) => s.started).toList(), [2, 2, 2]);
    expect(room.host.roster().every((r) => r.score == 0 && !r.finished), isTrue);

    room.host.endRound();
    room.run(500);
    expect(lina.player.clampTime(100), 0);
    for (final s in room.seats) {
      s.player.finish(7);
    }
    room.run(8000);
    room.host.backToLobby();
    room.run(6000);
    expect(lina.player.view().result, isFalse);
    expect(lina.player.view().head, 'You’re in');
  });

  test('a phone with a wrong clock still starts and stops with the others', () {
    final room = Room()..openHost();
    room.run(3000);
    final early = room.join('Early', skew: -61000), late = room.join('Late', skew: 95000), right = room.join('Right');
    room.run(6000);
    room.host.startRound();
    room.run(4750);
    expect(room.seats.map((s) => s.started).toList(), [0, 0, 0]);
    room.run(500);
    expect(room.seats.map((s) => s.started).toList(), [1, 1, 1]);
    room.run(20000);
    for (final s in [early, late, right]) {
      expect(s.player.clampTime(200), closeTo(100, 0.6));
    }
  });

  test('a late arrival joins a running round, but not in its last seconds', () {
    final room = Room()..openHost();
    room.run(3000);
    room.join('First');
    room.run(6000);
    room.host.startRound();
    room.run(35000);
    final late = room.join('Late');
    room.run(6000);
    expect(late.started, 1);
    expect(late.startLeft, lessThan(90));
    expect(late.startLeft, greaterThan(75));

    room.run(72000); // under fifteen seconds left
    final tooLate = room.join('TooLate');
    room.run(5000);
    expect(tooLate.started, 0);
    expect(tooLate.player.view().head, 'Round in progress');
  });

  test('the host can remove a player, and they stay out', () {
    final room = Room()..openHost();
    room.run(3000);
    final a = room.join('Stays'), b = room.join('Goes');
    room.run(6000);
    room.host.kick(b.player.id);
    room.run(3000);
    expect(b.kicked, isTrue);
    expect(b.player.on, isFalse);
    expect(a.kicked, isFalse);
    expect(room.host.roster().map((r) => r.name).toList(), ['Stays']);
    // Even if the same phone tries again, the host ignores it.
    final again = LivePlayer(id: b.player.id, name: 'Goes', code: room.code, open: room.hub.opener(), clock: () => room.hub.now)..join();
    room.hub.links.last.goLive();
    room.run(3000);
    expect(room.host.roster().map((r) => r.name).toList(), ['Stays']);
    expect(again.on, isFalse);
  });

  test('a player who leaves the lobby disappears from it', () {
    final room = Room()..openHost();
    room.run(3000);
    final a = room.join('Here');
    final b = room.join('Leaving');
    room.run(6000);
    expect(room.host.roster().length, 2);
    b.player.leave();
    room.run(1000);
    expect(room.host.roster().map((r) => r.name).toList(), ['Here']);
    expect(a.player.on, isTrue);
  });

  test('a second host board stands back until asked to take over', () {
    final room = Room()..openHost();
    room.run(3000);
    final player = room.join('Lina');
    room.run(6000);

    final second = LiveHost(code: room.code, open: room.hub.opener(), clock: () => room.hub.now)..open();
    room.hub.links.last.goLive();
    for (var i = 0; i < 16; i++) {
      room.run(250);
      second.tick();
    }
    expect(second.active, isFalse);
    expect(second.standBack, 'other');
    expect(room.host.active, isTrue);

    room.hub.now += 10; // a later moment than the first board started
    second.takeOver();
    room.run(250);
    expect(second.active, isTrue);
    expect(room.host.active, isFalse);
    expect(room.host.standBack, 'taken');
    // Players follow the newer board.
    for (var i = 0; i < 40; i++) {
      room.run(250);
      second.tick();
    }
    expect(second.roster().map((r) => r.name).toList(), ['Lina']);
    expect(player.player.view().head, 'You’re in');
  });

  test('a room takes sixty players and tells the next one it is full', () {
    final room = Room()..openHost();
    room.run(3000);
    for (var i = 0; i < liveMaxPlayers; i++) {
      room.join('P$i');
    }
    final extra = room.join('Extra');
    room.run(9000);
    expect(room.host.roster().length, liveMaxPlayers);
    expect(extra.player.view().text, contains('full'));
  });

  test('scores are kept sane and belong to the right round', () {
    final room = Room()..openHost();
    room.run(3000);
    final a = room.join('Lina');
    room.run(6000);
    room.host.startRound();
    room.run(6000);
    final link = room.hub.links.last;
    link.send(roomUp(room.code), 'me', {'id': a.player.id, 'n': 'Lina', 'r': 1, 's': 99999999, 'f': 0});
    expect(room.host.roster().single.score, 999999);
    link.send(roomUp(room.code), 'me', {'id': a.player.id, 'n': 'Lina', 'r': 7, 's': 5, 'f': 1}); // another round: ignored
    expect(room.host.roster().single.finished, isFalse);
    link.send(roomUp(room.code), 'me', {'id': 'bad id', 'n': 'Ghost', 'r': 1, 's': 5, 'f': 1});
    link.send(roomUp(room.code), 'me', {'id': 'ZZZZZZZZ', 'n': '   ', 'r': 1, 's': 5, 'f': 1});
    expect(room.host.roster().length, 1);
  });

  test('a saved room comes back after a restart, and a stale one starts fresh', () {
    final room = Room()..openHost();
    room.run(3000);
    room.join('Lina').player.score = 0;
    room.run(6000);
    room.host.startRound();
    room.run(8000);
    final text = jsonEncode(room.host.room.toJson());

    final back = HostRoom.fromJson(jsonDecode(text), now: room.hub.now);
    expect(back.hostId, room.host.room.hostId);
    expect(back.round, 1);
    expect(back.inLobby, isFalse);
    expect(back.players.values.single.name, 'Lina');

    final nextDay = HostRoom.fromJson(jsonDecode(text), now: room.hub.now + 24 * 3600 * 1000);
    expect(nextDay.inLobby, isTrue);
    expect(nextDay.players, isEmpty);
    expect(HostRoom.fromJson('broken', now: 0).players, isEmpty);
  });

  test('the boss fight part of a room state survives the trip over the wire', () {
    const state = RoomState(
      hostId: 'HOSTHOST',
      hostSince: 5,
      now: 99,
      phase: 'play',
      round: 2,
      t0: 50,
      dur: 120,
      rows: [],
      kicked: [],
      boss: BossInfo(level: 2, quiz: [7000], exam: [9000, 30000]),
    );
    final wire = jsonDecode(jsonEncode(state.toJson())) as Map<String, dynamic>;
    expect(wire['b'], {'l': 2, 'a': [7000], 'e': [9000, 30000]}); // the same letters the website uses
    final back = RoomState.parse(wire)!;
    expect(back.boss!.level, 2);
    expect(back.boss!.quiz, [7000]);
    expect(back.boss!.exam, [9000, 30000]);
    wire.remove('b');
    expect(RoomState.parse(wire)!.boss, isNull); // an ordinary round
    expect(BossInfo.parse({'l': 9, 'a': 'x'})!.level, 1);

    // He throws six quizzes and three final exams on his own, plus whatever the host asks for.
    final all = bossThrows(1000, back.boss!);
    expect(all.where((t) => !t.exam).length, bossQuizAt.length + 1);
    expect(all.where((t) => t.exam).length, bossExamAt.length + 2);
    expect(all.first.at, 1000 + bossQuizAt.first * 1000);
    expect(all.map((t) => t.id).toSet().length, all.length);
  });

  test('exam grades go by the number of papers that hit', () {
    expect([0, 1, 2, 3, 4, 5, 9].map(bossGrade).toList(), ['A+', 'A', 'B', 'C', 'D', 'F', 'F']);
    expect([0, 4, 5, 6].map(bossFailed).toList(), [false, false, true, true]);
    expect(bossHitsText(0), 'No paper touched you.');
    expect(bossHitsText(1), 'One paper hit you.');
    expect(bossHitsText(3), '3 papers hit you.');
  });

  test('boss fight: every phone sees each throw at the same moment, and nobody beats the teacher', () {
    final room = Room()..openHost();
    room.run(3000);
    // Omar's phone clock is four seconds fast: the throws still reach him with everyone else.
    final lina = room.join('Lina'), omar = room.join('Omar', skew: 4000);
    room.run(6000);
    expect(room.host.boss, isNull);
    expect(room.host.throwPapers(exam: false), isFalse); // nothing to throw in the lobby

    room.host.startRound(boss: true, level: 0);
    room.run(1000);
    expect(room.host.boss!.level, 0);
    expect(room.host.fighting, isFalse);
    expect(lina.player.view().boss, isTrue);
    expect(lina.player.view().count, 4);
    room.run(4250); // a quarter of a second into the fight
    expect(room.host.fighting, isTrue);
    expect(lina.player.bossFight && omar.player.bossFight, isTrue);
    expect(room.seats.every((s) => s.started == 1), isTrue);
    expect(lina.player.takeThrows(), isEmpty);
    expect(room.host.throwing, '');

    // The first quiz comes on its own ten seconds in. The papers leave his hand 1.4 seconds before they land.
    room.run(8250);
    expect(lina.player.takeThrows(), isEmpty);
    expect(omar.player.takeThrows(), isEmpty);
    room.run(250);
    final a = lina.player.takeThrows().single, b = omar.player.takeThrows().single;
    expect(a.exam, isFalse);
    expect(a.papers, bossQuizPapers[0]);
    expect(a.lands, closeTo(1.25, 0.01));
    expect(b.papers, a.papers);
    expect(b.lands, closeTo(a.lands, 0.01));
    expect(room.host.throwing, 'q');
    expect(lina.player.takeThrows(), isEmpty); // each throw is handed out once

    // The host asks for a final exam: it lands three seconds later, and then he has to rest.
    room.run(4000);
    expect(room.host.throwing, '');
    expect(room.host.throwRest, 0);
    expect(room.host.throwPapers(exam: true), isTrue);
    expect(room.host.throwPapers(exam: false), isFalse);
    expect(room.host.throwRest, 14);
    room.run(1500);
    expect(lina.player.takeThrows(), isEmpty);
    room.run(250);
    final e1 = lina.player.takeThrows().single, e2 = omar.player.takeThrows().single;
    expect(e1.exam && e2.exam, isTrue);
    expect(e1.papers, bossExamPapers[0]);
    expect(e1.lands, closeTo(1.25, 0.01));
    expect(e2.lands, closeTo(1.25, 0.01));
    expect(room.host.throwing, 'e');
    room.run(12250);
    expect(room.host.throwRest, 0);
    expect(room.host.throwPapers(exam: false), isTrue);
    expect(room.host.throwRest, 8);

    // A phone that slept through a throw gets no late surprise.
    lina.player.score = 99990; // no score, however large, ends the fight
    omar.player.score = 50;
    room.run(30000);
    expect(lina.player.takeThrows(), isEmpty);
    expect(room.host.fighting, isTrue);
    expect(room.host.phase, 'play');

    room.host.endRound();
    room.run(500);
    expect(room.host.fighting, isFalse);
    expect(room.host.throwPapers(exam: false), isFalse);
    lina.player.finish(lina.player.score, hits: 0);
    omar.player.finish(omar.player.score, hits: 6);
    room.run(6000);
    expect(room.host.phase, 'done');
    expect(room.host.boss, isNotNull);
    expect(lina.player.view().boss, isTrue);
    expect(lina.player.view().text, 'You came 1st of 2. No paper touched you. Nobody beats the teacher.');
    expect(omar.player.view().text, 'You came 2nd of 2. 6 papers hit you. Nobody beats the teacher.');
    expect(omar.player.view().hits, 6);
    expect(room.host.resultsText(), 'Coil class, round 1 (boss fight)\n1. Lina: 99990\n2. Omar: 50');

    // A saved boss fight comes back as one; the next ordinary round has no teacher.
    final saved = HostRoom.fromJson(jsonDecode(jsonEncode(room.host.room.toJson())), now: room.hub.now);
    expect(saved.boss!.level, 0);
    expect(saved.boss!.exam.length, 1);
    room.host.startRound();
    room.run(6000);
    expect(room.host.boss, isNull);
    expect(lina.player.bossFight, isFalse);
    expect(lina.player.playing, isTrue);
    room.run(12000);
    expect(lina.player.takeThrows(), isEmpty);
  });

  test('with no host the player is offered a round alone', () {
    final hub = Hub();
    final p = LivePlayer(id: 'AAAAAAAA', name: 'Lina', code: 'KMRT', open: hub.opener(), clock: () => hub.now)..join();
    expect(p.view().head, 'Joining');
    expect(p.view().solo, isFalse);
    hub.links.last.goLive();
    hub.now += 9000;
    p.tick();
    expect(p.view().head, 'Almost there');
    expect(p.view().solo, isTrue);
  });
}
