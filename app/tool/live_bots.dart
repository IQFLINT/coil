// Stand-in players and a stand-in host for trying a live class without a room full of phones.
// They use the same code as the app, so they also check that the app and the website agree.
//
//   dart run tool/live_bots.dart players COIL 5       five bots join the class and play each round
//   dart run tool/live_bots.dart host COIL            hosts the class: starts when someone is in the lobby
//
// COIL is the room the game itself uses. Any other four letters or digits give a room of your own to try things in.
//
// Options: --name=Bot (bots are called Bot1, Bot2 ...), --wait=N (host: start once N players are in),
// --play=SECONDS (host: end the round early), --rounds=N, --poll (skip WebSockets), --url=... --key=... (another server),
// --boss or --boss=easy|normal|hard (host: every round is a boss fight), --throw=SECONDS (host: ask for a quiz, then a
// final exam, this often).
// Each event is printed as one line of JSON. Press Ctrl+C, or type q and Enter, to leave.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:coil_app/live/host_room.dart';
import 'package:coil_app/live/net.dart';
import 'package:coil_app/live/player.dart';
import 'package:coil_app/live/protocol.dart';

int get _now => DateTime.now().millisecondsSinceEpoch;

void say(String who, String event, [Map<String, Object?> more = const {}]) {
  stdout.writeln(jsonEncode({'t': _now, 'who': who, 'ev': event, ...more}));
}

String _option(List<String> args, String name, String fallback) {
  final hit = args.where((a) => a.startsWith('--$name='));
  return hit.isEmpty ? fallback : hit.first.substring(name.length + 3);
}

Future<void> main(List<String> args) async {
  final plain = args.where((a) => !a.startsWith('--')).toList();
  if (plain.length < 2 || !{'players', 'host'}.contains(plain[0])) {
    stderr.writeln('Usage: dart run tool/live_bots.dart players ROOM [HOW MANY]\n       dart run tool/live_bots.dart host ROOM [--boss]');
    exitCode = 64;
    return;
  }
  final code = plain[1].toUpperCase();
  final config = LiveConfig(url: _option(args, 'url', defaultLive.url), key: _option(args, 'key', defaultLive.key));
  final poll = args.contains('--poll');
  final nets = <LiveNet>[];
  LiveLink open(List<String> rooms, LiveMessage onMessage, LiveStatus onStatus) {
    late final LiveNet net;
    net = LiveNet(
      rooms: rooms,
      onMessage: onMessage,
      config: config,
      pollOnly: poll,
      onStatus: (s) {
        onStatus(s);
        if (identical(net, nets.first)) say('net', s, {'via': net.via});
      },
    );
    nets.add(net);
    return net;
  }

  final done = Completer<void>();
  void quit() {
    if (!done.isCompleted) done.complete();
  }

  ProcessSignal.sigint.watch().listen((_) => quit());
  stdin.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
    if (line.trim() == 'q') quit();
  }, onError: (_) {});

  final void Function() stop;
  if (plain[0] == 'host') {
    stop = _host(code, open, args, quit);
  } else {
    stop = _players(code, plain.length > 2 ? int.parse(plain[2]) : 3, open, args);
  }
  await done.future;
  stop();
  await Future<void>.delayed(const Duration(milliseconds: 800)); // let the goodbyes go out
  exit(0);
}

void Function() _players(String code, int howMany, LinkOpener open, List<String> args) {
  final prefix = _option(args, 'name', 'Bot');
  final random = Random();
  final timers = <Timer>[];
  final players = <LivePlayer>[];
  for (var i = 1; i <= howMany; i++) {
    final who = '$prefix$i';
    final p = LivePlayer(id: randomId(random), name: who, code: code, open: open);
    players.add(p);
    var timeLeft = 0.0, score = 0.0, last = _now, shown = '';
    final pace = 4 + random.nextDouble() * 10; // points a second: every bot is a different player
    var hits = 0;
    p.onStart = (round, left) {
      timeLeft = left;
      score = 0;
      hits = 0;
      say(who, 'start', {'round': round, 'left': left, if (p.bossFight) 'boss': true});
    };
    p.onKicked = () => say(who, 'removed');
    p.join();
    timers.add(Timer.periodic(const Duration(milliseconds: 50), (_) {
      final now = _now, dt = (now - last) / 1000;
      last = now;
      if (p.playing) {
        score += pace * dt;
        p.score = score.floor() ~/ 10 * 10;
        timeLeft = p.clampTime(timeLeft - dt);
        // Boss fight: a bot sees every throw, and now and then a paper catches it.
        for (final t in p.takeThrows()) {
          final hit = random.nextInt(4) == 0;
          if (hit) hits++;
          say(who, 'throw', {'kind': t.exam ? 'exam' : 'quiz', 'papers': t.papers, 'lands': (t.lands * 1000).round(), if (hit) 'hit': hits});
        }
        if (timeLeft <= 0) {
          p.finish(p.score, hits: hits);
          say(who, 'finish', {'round': p.round, 'score': p.score, if (p.bossFight) 'hits': hits});
        }
      }
      p.tick();
      if (!p.on || p.playing) return;
      final v = p.view();
      final text = [v.result ? 'result' : 'lobby', v.head, if (v.count > 0) '${v.count}', v.text].where((s) => s.isNotEmpty).join(' | ');
      if (text != shown) {
        shown = text;
        say(who, v.result ? 'result' : 'lobby', {'text': text, if (v.result) 'acked': p.acked});
      }
    }));
  }
  return () {
    for (final t in timers) {
      t.cancel();
    }
    for (final p in players) {
      p.leave();
    }
  };
}

void Function() _host(String code, LinkOpener open, List<String> args, void Function() quit) {
  final wait = int.parse(_option(args, 'wait', '1'));
  final play = double.parse(_option(args, 'play', '$liveRoundSeconds'));
  final rounds = int.parse(_option(args, 'rounds', '1'));
  final boss = args.any((a) => a == '--boss' || a.startsWith('--boss='));
  final level = const {'easy': 0, 'hard': 2}[_option(args, 'boss', 'normal')] ?? 1;
  final throwEvery = double.parse(_option(args, 'throw', '0'));
  final host = LiveHost(code: code, open: open)..open();
  var shown = '', readyAt = 0, doneAt = 0, played = 0, lastThrow = 0, exam = false, doing = '';
  final timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
    host.tick();
    final ph = host.phase, rows = host.roster(), now = _now;
    final text = '$ph | ${host.netState} | ${host.active ? 'hosting' : (host.standBack.isEmpty ? 'listening' : 'standing back: ${host.standBack}')} | '
        '${rows.map((r) => '${r.name} ${r.score}${r.finished ? ' done' : ''}').join(', ')}';
    if (text != shown) {
      shown = text;
      say('host', ph, {'active': host.active, 'round': host.room.round, if (host.boss != null) 'boss': host.boss!.level, 'players': [for (final r in rows) [r.name, r.score, r.finished]]});
    }
    if (host.throwing != doing) {
      doing = host.throwing;
      if (doing.isNotEmpty) say('host', 'teacher throws', {'kind': doing == 'e' ? 'exam' : 'quiz'});
    }
    if (!host.active) return;
    if (host.fighting && throwEvery > 0 && now - lastThrow > throwEvery * 1000 && host.throwRest == 0 && host.throwPapers(exam: exam)) {
      say('host', 'pressed throw', {'kind': exam ? 'exam' : 'quiz'});
      lastThrow = now;
      exam = !exam;
    }
    if (ph == 'lobby') {
      if (rows.length < wait || played >= rounds) {
        readyAt = 0;
      } else if (readyAt == 0) {
        readyAt = now;
      } else if (now - readyAt > 3000) {
        readyAt = 0;
        host.startRound(boss: boss, level: level);
        say('host', 'pressed start', {'round': host.room.round, 't0': host.room.t0, if (boss) 'boss': level});
      }
    } else if (ph == 'play' && host.secondsLeft > 0 && liveRoundSeconds - host.secondsLeft >= play) {
      host.endRound();
      say('host', 'pressed end');
    } else if (ph == 'done') {
      if (doneAt == 0) {
        doneAt = now;
        played++;
      } else if (now - doneAt > 8000) {
        doneAt = 0;
        say('host', 'results', {'text': host.resultsText()});
        if (played >= rounds) {
          host.backToLobby();
          Timer(const Duration(seconds: 7), quit);
        } else {
          host.startRound(boss: boss, level: level);
          say('host', 'pressed start', {'round': host.room.round, 't0': host.room.t0, if (boss) 'boss': level});
        }
      }
    }
  });
  return () {
    timer.cancel();
    host.close();
  };
}
