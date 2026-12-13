// The two live screens, driven through a whole class with an in-memory server:
// what a player sees from the lobby to the result, and what the host board shows.
import 'package:coil_app/game/engine.dart';
import 'package:coil_app/live/host_room.dart';
import 'package:coil_app/live/player.dart';
import 'package:coil_app/live/protocol.dart';
import 'package:coil_app/ui/dpad.dart';
import 'package:coil_app/ui/game_board.dart';
import 'package:coil_app/ui/host_screen.dart';
import 'package:coil_app/ui/live_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_hub.dart';

void main() {
  /// A phone-sized screen, so anything that does not fit shows up as a failure.
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  /// Scrolls to a button, then taps it.
  Future<void> tapOn(WidgetTester tester, Finder finder) async {
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pump();
    await tester.tap(finder);
    await tester.pump();
  }

  testWidgets('a player goes from the lobby to a result without typing a score', (tester) async {
    phone(tester);
    final hub = Hub();
    int clock() => hub.now;
    final host = LiveHost(code: 'KMRT', open: hub.opener(), clock: clock)..open();
    hub.links.last.goLive();

    Future<void> run(int ms) async {
      for (var t = 0; t < ms; t += 250) {
        hub.now += 250;
        host.tick();
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    LiveExit? exit;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                exit = await Navigator.of(context)
                    .push(MaterialPageRoute<LiveExit>(builder: (_) => LiveScreen(name: 'Lina', code: 'KMRT', open: hub.opener(), clock: clock)));
              },
              child: const Text('join'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('join'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Joining'), findsOneWidget);
    expect(find.text('Connecting to your class.'), findsOneWidget);

    hub.links.last.goLive();
    await run(9000);
    expect(host.active, isTrue);
    expect(find.text('You’re in'), findsOneWidget);
    expect(find.textContaining('1 player in the lobby'), findsOneWidget);
    expect(find.text('LEAVE'), findsOneWidget);

    host.startRound();
    await run(1000);
    expect(find.text('Get ready'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);

    await run(4500);
    expect(find.text('Get ready'), findsNothing);
    expect(find.text('LEAVE'), findsNothing);
    expect(find.text('SCORE'), findsOneWidget);
    expect(find.text('TIME'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^(2:00|1:5\d)$')), findsOneWidget);
    expect(find.byType(DPad), findsOneWidget);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up_rounded));
    await run(3000);

    host.endRound();
    await run(1500);
    expect(find.text('Time!'), findsOneWidget);
    await run(9000);
    expect(host.phase, 'done');
    expect(host.roster().single.finished, isTrue);
    expect(find.text('You came 1st of 1. Stay here for the next round.'), findsOneWidget);
    expect(find.textContaining('1. Lina'), findsOneWidget);

    host.backToLobby();
    await run(6000);
    expect(find.text('Time!'), findsNothing);
    expect(find.text('You’re in'), findsOneWidget);

    host.kick(host.roster().single.id);
    await run(3000);
    await tester.pumpAndSettle();
    expect(exit, LiveExit.removed);
    expect(find.text('join'), findsOneWidget);
    host.close();
  });

  testWidgets('with no connection the player is offered a round alone', (tester) async {
    phone(tester);
    final hub = Hub();
    await tester.pumpWidget(MaterialApp(home: LiveScreen(name: 'Lina', code: 'KMRT', open: hub.opener(), clock: () => hub.now)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('PLAY ON MY OWN'), findsNothing);
    hub.now += 9000;
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('PLAY ON MY OWN'), findsOneWidget);
    await tester.tap(find.text('PLAY ON MY OWN'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    // The round alone has the two-minute clock and no lobby card.
    expect(find.text('PLAY ON MY OWN'), findsNothing);
    expect(find.text('TIME'), findsOneWidget);
  });

  testWidgets('the host board runs a class: lobby, start, clock, ranking', (tester) async {
    phone(tester);
    final hub = Hub();
    int clock() => hub.now;
    final players = <LivePlayer>[];

    Future<void> run(int ms) async {
      for (var t = 0; t < ms; t += 250) {
        hub.now += 250;
        for (final p in players) {
          p.tick();
        }
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    await tester.pumpWidget(MaterialApp(home: HostScreen(open: hub.opener(), clock: clock)));
    // One class, one room: there is no class code to read out, only the QR code.
    expect(find.text('Scan to play'), findsOneWidget);
    expect(find.text('COIL'), findsNothing);
    expect(find.text('CHANGE CODE'), findsNothing);
    expect(find.text('CONNECTING'), findsOneWidget);
    hub.links.last.goLive();
    await run(3000);
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.text('Lobby'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'START ROUND')).onPressed, isNull);

    for (final (i, name) in ['Lina', 'Omar', 'Sawda'].indexed) {
      final p = LivePlayer(id: 'PLAYER0${i + 1}', name: name, code: 'COIL', open: hub.opener(), clock: clock);
      p.onStart = (_, _) {};
      players.add(p..join());
      hub.links.last.goLive();
    }
    await run(2000);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('players in the lobby'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Omar'), findsOneWidget);

    // Tapping a name twice removes that player.
    await tapOn(tester, find.widgetWithText(ActionChip, 'Sawda'));
    expect(find.text('Remove Sawda?'), findsOneWidget);
    await tapOn(tester, find.text('Remove Sawda?'));
    await run(2500);
    expect(find.text('Sawda'), findsNothing);
    expect(players[2].on, isFalse);
    expect(find.text('2'), findsOneWidget);

    await tapOn(tester, find.text('START ROUND'));
    await run(1000);
    expect(find.text('Round 1 starts in'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    await run(4500);
    expect(find.text('Round 1'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^(2:00|1:5\d)$')), findsOneWidget);
    expect(players.take(2).every((p) => p.playing), isTrue);

    players[0].score = 40;
    players[1].score = 90;
    await run(9000);
    expect(find.text('Playing'), findsNWidgets(2));
    expect(find.text('90'), findsOneWidget);

    await tapOn(tester, find.text('END ROUND NOW'));
    for (final p in players.take(2)) {
      p.finish(p.score);
    }
    await run(9000);
    expect(find.text('Round 1 results'), findsOneWidget);
    expect(find.text('Finished'), findsNWidgets(2));
    expect(find.text('NEXT ROUND'), findsOneWidget);
    expect(find.text('COPY RESULTS'), findsOneWidget);
    final omar = tester.getTopLeft(find.text('Omar')).dy, lina = tester.getTopLeft(find.text('Lina')).dy;
    expect(omar, lessThan(lina));
    expect(players[1].view().text, 'You came 1st of 2. Stay here for the next round.');

    await tapOn(tester, find.text('BACK TO LOBBY'));
    await run(1000);
    expect(find.text('Lobby'), findsOneWidget);

    // The form for scores typed by hand is still there for a room with no internet.
    final page = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.textContaining('No internet in the room?'), 200, scrollable: page);
    await tapOn(tester, find.textContaining('No internet in the room?'));
    await run(1000);
    await tester.scrollUntilVisible(find.text('ADD'), 200, scrollable: page);
    expect(find.text('ADD'), findsOneWidget);
    expect(find.text('Scores added by hand'), findsOneWidget);
  });

  // The boss fight on a usual phone and on a small one.
  for (final (label, size) in [('a phone', const Size(360, 720)), ('a small phone', const Size(320, 568))]) {
    testWidgets('boss fight on $label: the teacher stands above the board and throws papers into it', (tester) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final hub = Hub();
      int clock() => hub.now;
      final host = LiveHost(code: 'KMRT', open: hub.opener(), clock: clock)..open();
      hub.links.last.goLive();

      Future<void> run(int ms, {int step = 250}) async {
        for (var t = 0; t < ms; t += step) {
          hub.now += step;
          host.tick();
          await tester.pump(Duration(milliseconds: step));
        }
      }

      await tester.pumpWidget(MaterialApp(home: LiveScreen(name: 'Lina', code: 'KMRT', open: hub.opener(), clock: clock)));
      await tester.pump(const Duration(milliseconds: 400));
      hub.links.last.goLive();
      await run(9000);
      expect(find.text('You’re in'), findsOneWidget);
      expect(find.text('LINA'), findsOneWidget); // the lobby card shows the name, and no class code
      expect(find.textContaining('KMRT'), findsNothing);
      final teacher = find.byKey(const ValueKey('teacher')), boardFinder = find.byType(GameBoard);
      expect(teacher, findsNothing);
      final plain = tester.getSize(boardFinder);

      host.startRound(boss: true, level: 2);
      await run(1000);
      expect(find.byKey(const ValueKey('boss-title')), findsOneWidget);
      expect(find.text('Get ready'), findsNothing);
      expect(find.text('4'), findsOneWidget);

      await run(4500);
      // The fight is on: he is above the board, the board is still square, the arrows are still on screen.
      expect(teacher, findsOneWidget);
      expect(find.text('ASST. LEC ZAKARIYA'), findsOneWidget);
      expect(find.byKey(const ValueKey('boss-title')), findsNothing);
      final board = tester.getRect(boardFinder);
      expect(board.width, closeTo(board.height, 0.01));
      expect(board.width, lessThanOrEqualTo(plain.width));
      expect(board.width, greaterThan(200));
      expect(tester.getRect(teacher).bottom, lessThanOrEqualTo(board.top + 3));
      expect(tester.getRect(teacher).height, inInclusiveRange(54, 112));
      expect(tester.getRect(find.byType(DPad)).bottom, lessThanOrEqualTo(size.height));
      final e = tester.widget<GameBoard>(boardFinder).engine;
      expect(e.papers, isEmpty);

      // He walks along the top edge.
      final x1 = tester.getCenter(teacher).dx;
      await run(2000, step: 50);
      final x2 = tester.getCenter(teacher).dx;
      expect((x2 - x1).abs(), greaterThan(20));
      expect(find.text('Pop quiz!'), findsNothing);

      // Ten seconds in he throws the first quiz. He stands still while the papers fly, then they lie on the board.
      await run(6500, step: 50);
      expect(find.text('Pop quiz!'), findsOneWidget);
      expect(e.papers.length, bossQuizPapers[2]);
      expect(e.papers.every((p) => !p.exam), isTrue);
      expect(e.papers.any((p) => !p.landed), isTrue);
      final x3 = tester.getCenter(teacher).dx;
      await run(500, step: 50);
      expect(tester.getCenter(teacher).dx, x3);
      await run(1500, step: 50);
      expect(e.papers.where((p) => !p.landed), isEmpty);

      // Running into a paper is a hit: a crash, a restart, and the round goes on.
      for (var i = 0; i < 60 && (e.dead || e.head.x > 16); i++) {
        await run(100, step: 50);
      }
      e.papers.add(Paper(Cell(e.head.x + 2, e.head.y), 0, 7, 0, false, 0.5));
      await run(700, step: 50);
      expect(e.hits, greaterThanOrEqualTo(1));
      expect(find.text('TIME'), findsOneWidget);

      // The host asks for a final exam.
      await run(3000);
      expect(host.throwPapers(exam: true), isTrue);
      await run(2000, step: 50);
      expect(find.text('Final exam!'), findsOneWidget);
      expect(e.papers.where((p) => p.exam).length, bossExamPapers[2]);

      host.endRound();
      await run(1500);
      final hits = e.hits;
      expect(teacher, findsNothing);
      expect(find.text(bossFailed(hits) ? 'Failed!' : 'Class dismissed!'), findsOneWidget);
      expect(find.text('Exam grade ${bossGrade(hits)}'), findsOneWidget);
      expect(find.text('Time!'), findsNothing);
      await run(9000);
      expect(host.phase, 'done');
      expect(find.text('You came 1st of 1. ${bossHitsText(hits)} Nobody beats the teacher.'), findsOneWidget);
      expect(tester.getSize(boardFinder), plain); // the board has its full size back

      // An ordinary round afterwards has no teacher and no papers.
      host.startRound();
      await run(1000);
      expect(find.text('Get ready'), findsOneWidget);
      await run(5000);
      expect(teacher, findsNothing);
      expect(find.text('ASST. LEC ZAKARIYA'), findsNothing);
      await run(11000);
      expect(tester.widget<GameBoard>(boardFinder).engine.papers, isEmpty);
      expect(tester.getSize(boardFinder), plain);
      host.close();
    });
  }

  testWidgets('the host board runs a boss fight: strength, the two throw buttons, and the teacher always wins', (tester) async {
    phone(tester);
    final hub = Hub();
    int clock() => hub.now;
    final players = <LivePlayer>[];

    Future<void> run(int ms) async {
      for (var t = 0; t < ms; t += 250) {
        hub.now += 250;
        for (final p in players) {
          p.tick();
        }
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    bool enabled(String label) => tester.widget<FilledButton>(find.widgetWithText(FilledButton, label)).onPressed != null;

    await tester.pumpWidget(MaterialApp(home: HostScreen(open: hub.opener(), clock: clock)));
    hub.links.last.goLive();
    await run(3000);
    expect(find.text('START BOSS FIGHT'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'START BOSS FIGHT')).onPressed, isNull); // nobody to fight yet
    for (final (i, name) in ['Lina', 'Omar'].indexed) {
      final p = LivePlayer(id: 'PLAYER0${i + 1}', name: name, code: 'COIL', open: hub.opener(), clock: clock);
      p.onStart = (_, _) {};
      players.add(p..join());
      hub.links.last.goLive();
    }
    await run(2000);

    // Pick the strength, then start.
    expect(find.text('Boss strength'), findsOneWidget);
    await tapOn(tester, find.text('Normal'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Hard').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tapOn(tester, find.text('START BOSS FIGHT'));
    await run(1000);
    expect(find.text('Boss fight starts in'), findsOneWidget);
    expect(find.byKey(const ValueKey('boss-title')), findsOneWidget);
    expect(players[0].view().boss, isTrue);

    await run(4500);
    expect(find.text('Boss fight'), findsOneWidget);
    expect(find.byKey(const ValueKey('teacher')), findsOneWidget);
    expect(find.text('BOSS: ASST. LEC ZAKARIYA'), findsOneWidget);
    expect(find.text('He cannot be beaten. Dodge his papers and top the class.'), findsOneWidget);
    expect(players.every((p) => p.playing && p.bossFight), isTrue);
    expect(enabled('POP QUIZ!') && enabled('FINAL EXAM!'), isTrue);
    expect(find.text('START BOSS FIGHT'), findsNothing);

    // Pop quiz: every phone gets it three seconds later, and both buttons rest for eight.
    await tapOn(tester, find.text('POP QUIZ!'));
    expect(enabled('POP QUIZ! (8)') || enabled('FINAL EXAM! (8)'), isFalse);
    await run(2000);
    expect(find.text('Pop quiz!'), findsOneWidget);
    for (final p in players) {
      final t = p.takeThrows().single;
      expect(t.exam, isFalse);
      expect(t.papers, bossQuizPapers[2]); // hard
    }
    players[0].score = 40;
    players[1].score = 90;
    await run(6500);
    expect(enabled('POP QUIZ!') && enabled('FINAL EXAM!'), isTrue);

    // Final exam: more papers, a longer rest.
    for (final p in players) {
      p.takeThrows(); // the quiz he threw on his own meanwhile
    }
    await tapOn(tester, find.text('FINAL EXAM!'));
    expect(enabled('POP QUIZ! (14)') || enabled('FINAL EXAM! (14)'), isFalse);
    await run(2000);
    expect(find.text('Final exam!'), findsOneWidget);
    expect(players[1].takeThrows().where((t) => t.exam).single.papers, bossExamPapers[2]);

    await tapOn(tester, find.text('END ROUND NOW'));
    players[0].finish(players[0].score, hits: 5);
    players[1].finish(players[1].score, hits: 0);
    await run(9000);
    expect(find.text('Boss fight results'), findsOneWidget);
    expect(find.text('The teacher wins again!'), findsOneWidget);
    expect(find.text('Nobody beats him. Top of the class: Omar with 90.'), findsOneWidget);
    expect(find.text('POP QUIZ!'), findsNothing);
    expect(find.text('NEXT ROUND'), findsOneWidget);
    expect(find.text('BOSS FIGHT'), findsOneWidget);
    expect(players[0].view().text, 'You came 2nd of 2. 5 papers hit you. Nobody beats the teacher.');
    expect(players[1].view().text, 'You came 1st of 2. No paper touched you. Nobody beats the teacher.');

    // Back in the lobby the teacher is gone until the next fight.
    await tapOn(tester, find.text('BACK TO LOBBY'));
    await run(1000);
    expect(find.text('Lobby'), findsOneWidget);
    expect(find.byKey(const ValueKey('teacher')), findsNothing);
    expect(find.text('START BOSS FIGHT'), findsOneWidget);
  });
}
