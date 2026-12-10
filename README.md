# Chess Assistant

On-device chess move assistant for the Chess.com iOS app. It draws suggestions as arrows on the board, either the strongest move from a bundled Stockfish 18 or a human-like move from the Maia 3 neural network.

Everything runs locally on the device. No network requests, and no move data leaves your phone.

## Post-game review

After a game, open the ♟ menu and tap **Game review timeline**. Drag across the graph or use Previous and Next to see the position, the move played, and Stockfish’s choice. A higher point on the graph favors White. **Biggest drop** jumps to the move that cost either player the most estimated winning chances.

Tap **Retry my 3 biggest misses** to replay up to three of your own moves, largest loss first. Tap a piece and its destination on the practice board. You can also tap **Retry this move** on a qualifying timeline entry. After you move, you can see Stockfish’s choice and play through its best reply to your attempt. Promotion lets you choose the piece. A move qualifies when it differs from Stockfish’s choice and loses more than five percentage points of estimated win probability.

The assistant keeps the three most recent recordings on-device while enabled. Review uses Stockfish at depth 12 regardless of the live engine or ELO setting. If a board exposes only snapshots and the assistant misses a move, the graph shows a gap and excludes that transition from retries. You can select your side if the app couldn’t identify it.

## Changes in v2.5.5

Display now keeps the thickness buttons at full height. Set Eval Label Opacity from 0% to 100% to fade the score and its background independently of the arrow, or switch off Eval Labels.

## Changes in v2.5.4

In **Display**, set arrow opacity as low as 1%, choose Super Thin, or turn off outlines for all arrows. The separate Button Opacity slider ranges from 0% to 100%. Tap the button’s usual spot to open the menu even when it is invisible.

## Changes in v2.5.3

- With Move Analysis enabled, the settings panel updates your accuracy and move grade as soon as the engine finishes evaluating your move.
- Resuming from the menu or floating button immediately analyzes the current position. You can pause on your turn and get a new arrow before you move.
- The IPA links the assistant library once, fixing the immediate launch crash reported on iOS 27.2.1. The engines now load on demand.

The fork maintainer tested these fixes on iOS 27.2.1 with Chess.com 4.10.22.

## Features

Two engines to pick from. Stockfish 18 is statically linked with its NNUE nets embedded, and always goes for the strongest move. Maia 3 runs as a CoreML model and instead plays what a human around 1300 to 1900 ELO would play.

- ELO slider from 400 to 3500, mapped to search depth plus skill level and UCI_LimitStrength
- Up to 3 candidate arrows, each labeled with its own eval
- Centipawn or win percentage on the floating button
- Move Analysis grades every move you play from Brilliant to Blunder, tracks accuracy, and shows the full breakdown in the settings panel
- Auto Play answers for you once your opponent moves. The delay is adjustable from 0 to 5 seconds with about a second of random jitter, and roughly 10% of the time it plays the second-best move so the choices look less mechanical. In puzzles it always plays the correct solution.
- Long-press the floating ♟ button to pause or resume the assistant right away
- Live detection of about 40 openings, including the Ruy Lopez, Najdorf, Caro-Kann and Queen's Gambit, shown in the panel
- One tap copies the current FEN to your clipboard
- Accuracy stats, move grades and opening tracking reset when a game ends, detected on-device from checkmate or stalemate
- Arrow styling: color by eval or solid green, thin to thick shafts, adjustable opacity
- A ⚡ button that applies safer settings in one tap (ELO 1000, Maia on, Auto Play off)

Works in online games, bot games and puzzles.

## Install

### iPhone IPA

Download the `.ipa` asset from this fork’s release. Sign it with your developer certificate and install it using your usual sideloading tool. The IPA includes Chess.com 4.10.22 and the assistant. [Download v2.5.5](https://github.com/itzzzryze/chess-assistant/releases/tag/v2.5.5)

### Jailbroken (rootless)

Install the arm64 `.deb` from the same release with Sileo or Zebra, then respring and open Chess.com.

## Usage

1. Open Chess.com and start any game.
2. Tap the floating ♟ button to open the settings panel. Long-press it to pause or resume instantly.
3. Set your ELO and turn on Maia, Auto Play or Move Analysis as you like. The ⚡ button applies safer settings for you.
4. Arrows appear on the board when it's your turn. With Auto Play on, the move gets played for you.

Debug Log in the panel shows recent events such as FEN detection, engine responses and which hooks installed. FEN copies the current position.

> Warning: using an assistant breaks Chess.com's fair-play policy and can get your account banned. Anything above roughly 1500 ELO is much easier to detect.

## Building

Requires [Theos](https://theos.dev) with the iOS SDK:

```bash
# clone Stockfish and fetch its NNUE nets
git clone --depth 1 --branch sf_18 https://github.com/official-stockfish/Stockfish.git sf
cd sf/src && make net && cd ../..

# cross-compile Stockfish for iOS arm64 into a static lib
cd sf/src
SDK=$(xcrun -sdk iphoneos --show-sdk-path)
CXX=$(xcrun -sdk iphoneos -f clang++)
for f in $(find . -name '*.cpp'); do
  $CXX -arch arm64 -isysroot "$SDK" -miphoneos-version-min=15.0 \
       -std=c++17 -O3 -DNDEBUG -fno-exceptions \
       -DUSE_PTHREADS -DIS_64BIT -DUSE_POPCNT -DUSE_NEON=8 -I. -w \
       -c "$f" -o "$f.o"
done
ar rcs libstockfish.a $(find . -name '*.cpp.o' ! -name 'main.cpp.o')
cd ../..

# build the deb (Maia model is fetched separately)
make package FINALPACKAGE=1
```

CI does all of this automatically. See [.github/workflows/build.yml](.github/workflows/build.yml). The Maia 3 CoreML model (`maia3_5m.mlpackage`) is downloaded from the upstream project's `maia-model` release during packaging and installed to `/var/jb/Library/Application Support/Chess/`.

## Project layout

| File | Purpose |
|------|---------|
| `Tweak.xm` | Main tweak: board/FEN detection, arrow rendering, settings UI, auto play |
| `engine.mm` | Stockfish embedded via UCI stream redirection (`EngineGo`, FEN legality, legal-move enumeration) |
| `maia.mm` | Maia 3 CoreML inference wrapper |
| `web/` | Landing page / repo site |
| `Makefile` | Theos tweak build (`com.chess.assistant`, rootless) |
| `.github/workflows/` | CI: builds libstockfish.a + .deb, publishes releases & apt repo |

## Credits

- @itzzzryze maintains this fork and tested the iOS fixes. [GitHub](https://github.com/itzzzryze)
- Made by @epicccccc ([YouTube](https://youtube.com/@epicccccc), Discord: `itzzace.`)
- Yousseif ([usif-x](https://github.com/usif-x)) upgraded the engine to Stockfish 18 and added Auto Play with human-like timing and puzzle solving, quick pause, opening detection, Copy FEN, auto stats reset and other tweak updates
- [Stockfish](https://stockfishchess.org), the GPL v3 chess engine
- [chess.js 1.4.0](https://github.com/jhlywa/chess.js/tree/v1.4.0), BSD-2-Clause, validates and replays moves on the offline review board
- [Maia 3](https://github.com/CSSLab/maia3), human-like chess AI

Licensed under GPL v3 where applicable, because of the Stockfish linkage.
