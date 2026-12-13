# Coil (Flutter)

A snake game written in Flutter and Dart, for one player or a whole class. It follows the same rules as the Coil website, so app and web players can share a class round.

## Run it

You need Flutter 3.50 or newer. If yours is older, run `flutter upgrade` first.

```
flutter pub get
flutter run
```

Other useful commands:

| Command | What it does |
| --- | --- |
| `flutter test` | Runs the 39 tests |
| `flutter build apk` | Makes an installable Android file in `build/app/outputs/flutter-apk/` |
| `flutter build web` | Makes a web version in `build/web/` |
| `dart run tool/live_bots.dart players COIL 5` | Five stand-in players join the class, to try it without a room full of phones |
| `dart run tool/live_bots.dart host TEST --boss` | A stand-in host runs a boss fight in a room of its own called TEST |

The APK built this way runs on Android 7.0 and newer. It is signed with Flutter's debug key, which is fine for installing it yourself or handing it in, but the Play Store needs your own signing key.

## How to play

- Steer with the arrow buttons under the board, or swipe. On a keyboard, use the arrow keys or WASD.
- Eat berries to grow. Eat the next one before the bar empties and the multiplier climbs, up to ×8.
- Every fifth berry drops a timed star worth 50 × your multiplier.
- Power-ups: Ghost (pass through yourself), Slow, Trim (drop 5 segments), Double (twice the points).
- Modes: Walls, Wrap (edges join up), Gauntlet (a new block every fourth berry).

## Class challenge

A class plays together: everyone waits in a lobby, starts at the same moment, and the scores reach the host on their own.

- **The host** taps Host a class and shows the screen. It has a QR code that opens the website (https://iqflint.github.io/coil/) ready to join.
- **Players** tap Class challenge, type a name, and land in the lobby. There is one class and one room, so there is no code to type. Players on the website join the same lobby.
- The host presses **Start round**. A five-second countdown starts every phone together, and everyone plays the same board for two minutes. A crash costs length and combo, never score.
- When time is up each player sees their place, and the host board shows the ranking. Then the host starts the next round or goes back to the lobby.
- On the host board, tapping a name in the lobby twice removes that player.

How it works: the phones pass small messages through one Supabase Realtime room. The host sends the room's state (phase, start time, ranking); each player sends a name and a score. Nothing is stored on a server. Phones start together even when their clocks are wrong, because each one measures the difference to the host's clock.

### Boss fight

The host can press **Start boss fight** instead of Start round. The round is the same two minutes, with the teacher added:

- He stands **above** the board, outside the play area, and walks along its top edge.
- He throws **quiz papers** into the board (on his own at 10, 24, 38, 52, 66 and 80 seconds) and **final exams** near the end (94, 103 and 112 seconds). A paper is in the air for 1.4 seconds, with its landing square marked, then lies on the board for a few seconds.
- Running into a paper is a crash like any other: it costs length and combo, never score. It also counts against the player's **exam grade**: no hits A+, one A, two B, three C, four D, five or more F.
- **He cannot be beaten.** There is no health bar. The round is ranked by score as usual, and the result card adds the exam grade.
- The host picks his strength (Easy, Normal or Hard: 4, 6 or 8 quiz papers a throw and 8, 11 or 14 exam papers) and can press **Pop quiz!** or **Final exam!** to make him throw three seconds later. He rests 8 seconds after a quiz and 14 after a final exam.

Every phone works the throws out from the host's clock, so the papers fly everywhere at the same moment. Where each paper lands is chosen on each phone. His name and the papers' numbers are at the top of `lib/live/protocol.dart`; his pictures are in `assets/boss/`.

No internet in the room? After a few seconds a player is offered **Play on my own**: the same two-minute round, ending with a score and a three-character check code. The host types those in under "No internet in the room? Add scores by hand", and a score whose check code matches is marked Checked.

Good to know:

- A room takes up to 60 players.
- Keep the host screen open during a class. The app keeps the screen awake in the lobby and on the host board.
- The live part needs the Supabase project to be awake. A free project pauses after about a week without use and can be restored from the Supabase dashboard.
- Scores are reported by each phone, so this is for fun, not for grading.

## How the code is organised

| File | What it does |
| --- | --- |
| `lib/main.dart` | Starts the app and sets the theme |
| `lib/store.dart` | Saves best scores, name, boss strength and the host board |
| `lib/game/engine.dart` | All the game rules, in plain Dart with no Flutter imports |
| `lib/game/ai.dart` | The autopilot that plays on the menu |
| `lib/game/host.dart` | Host board data for scores typed by hand: results, ranking, the QR link |
| `lib/live/protocol.dart` | The messages of a live class and the boss fight's numbers, shared with the website |
| `lib/live/net.dart` | The connection: WebSocket, with long-polling as a fallback |
| `lib/live/player.dart` | A player's side: lobby, shared start, score reports, the teacher's throws |
| `lib/live/host_room.dart` | The host's side: lobby, countdown, ranking, removing players, boss fight |
| `lib/ui/home_screen.dart` | Menu: mode picker, class challenge form |
| `lib/ui/game_screen.dart` | A run: score strip, board, arrow pad, pause and result cards |
| `lib/ui/live_screen.dart` | A live class from the player's seat: lobby, countdown, round, result |
| `lib/ui/host_screen.dart` | Host board screen: live panel, boss fight buttons, scores by hand, the QR painter |
| `lib/ui/boss.dart` | The teacher above the board, his speech bubble and the flying papers |
| `assets/boss/` | The teacher's pictures |
| `lib/ui/game_board.dart` | Frame loop (`Ticker`), particles, vibration |
| `lib/ui/board_painter.dart` | Draws the board with a `CustomPainter` |
| `lib/ui/dpad.dart` | The arrow buttons |
| `lib/ui/palette.dart` | Colours and mode names |
| `tool/live_bots.dart` | Stand-in players and a stand-in host for trying a class |
| `test/` | Tests for the rules, the host board, and a whole live class played in memory |

Packages used: `shared_preferences` (saving), `qr` (QR code data), `http` and `web_socket_channel` (the live class) and `wakelock_plus` (keeps the screen on during a class). The game has no sound; it vibrates instead.
