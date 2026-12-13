# Coil

A snake game for one player or a whole class. Play it at https://iqflint.github.io/coil/

**Android app:** download [coil.apk](https://github.com/IQFLINT/coil/raw/main/coil.apk) and open it on the phone to install (allow installing from your browser or file manager if the phone asks). It plays in the same classes as the website. The app's Flutter source is in the [`app`](app) folder.

## Run a class

1. Open the host board on the projector: https://iqflint.github.io/coil/#host
2. Students scan the QR code shown there (also saved as `coil-class-qr.png`) and type a name. That is all: there is no class code. Without a camera, they open https://iqflint.github.io/coil/ and tap **Class challenge**.
3. Their names appear in the lobby. Press **Start round**. A five-second countdown starts every phone at the same moment.
4. Everyone plays the same two minutes. Scores arrive on the host board on their own, and the final ranking shows when time is up.
5. Press **Next round** to go again, or **Back to lobby**.

Keep the host board tab open and in front while a class is playing. Tap a name in the lobby twice to remove it. A room holds up to 60 players.

## Boss fight

Press **Start boss fight** instead of Start round. The teacher stands above every board, walks along its top edge and throws papers into it.

- **Quizzes** come every 14 seconds or so, and **final exams** (more papers, and they stay longer) in the last 25 seconds. A marked square shows where each paper will land.
- Running into a paper costs length and combo, like any crash, and lowers that player's exam grade: no hits is an A+, five or more is an F.
- The teacher cannot be beaten. The ranking is by score as usual, and every player also sees their exam grade.
- While the fight is on, the host board has **Pop quiz!** and **Final exam!** buttons that make him throw at everyone three seconds later.
- **Boss strength** (Easy, Normal, Hard) sets how many papers he throws.

The teacher's name and pictures are in `index.html` (`BOSS.name`) and the `boss` folder.

## How the live part works

- The page is a static site. The lobby, the shared start and the scores travel through one Supabase Realtime room that everyone shares. Nothing is stored on a server.
- The host board sends the room's state to everyone. Each player sends a name and score to the host only.
- Players listen over a WebSocket. On networks that block WebSockets the page switches to long-polling over plain HTTPS.
- If the live server cannot be reached, players can tap **Play on my own**. They get a score and a three-character check code, and the host can type those in under "No internet in the room?".

## Files

| File | What it does |
| --- | --- |
| `index.html` | The game, the lobby and the host board |
| `qrcode.js` | Draws the QR code (qrcode-generator 1.4.4, MIT licence) |
| `manifest.json`, `icon-*.png`, `apple-touch-icon.png` | Let phones add the game to the home screen |
| `coil-class-qr.png` | A printable QR card for the class round |
| `boss/` | The teacher's pictures for the boss fight |
| `app/` | The Android app in Flutter (Dart), with its own [README](app/README.md) |
| `coil.apk` | The Android app, ready to install. Signed with Flutter's debug key: fine to install yourself, not for the Play Store |

The website has nothing to build. To build the app, see `app/README.md`.
