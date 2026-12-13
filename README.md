# Coil

A snake game for one player or a whole class. Play it at https://iqflint.github.io/coil/

## Run a class

1. Open the host board: https://iqflint.github.io/coil/#host
2. Students scan the QR code shown there (also saved as `coil-class-qr.png`) and type a name. The class code is already filled in.
3. Everyone plays the same two-minute round. At the end each student sees a score and a three-character check code.
4. Type the scores into the host board. Scores whose check code matches rank first.

## Files

| File | What it does |
| --- | --- |
| `index.html` | The game and the host board |
| `qrcode.js` | Draws the QR code (qrcode-generator 1.4.4, MIT licence) |
| `manifest.json`, `icon-*.png`, `apple-touch-icon.png` | Let phones add the game to the home screen |
| `coil-class-qr.png` | A printable QR card for the class round |

There is nothing to build. The page works from any web host.
