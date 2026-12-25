# Auto Play checks

Run commands from the repository root. No test connects to a chess account.

## Quick checks

Use a C++17 compiler and Node 20 or newer. These checks cover settings ranges, time formats, clock selection, search budgets, manual openings, touch sequences and PGN export. The pacing suite replays 50,000 seeded turns with coarse readings, missing labels, clock corrections and increments. It checks that a pending deadline never moves later and that time pressure removes any remaining wait.

```bash
tests/autoplay/run.sh
python3 tests/study-pressure.py
node --test tests/lichess-review.test.cjs
```

## Stockfish on the host

The engine suite checks conditional recaptures for both sides, forced mates, ambiguous captures, pins, poisoned exchanges, special captures and cancellation. The six regression positions cover Bxf6, Bxe4 and cxd5 with Black defending, then the color-reversed positions. A sound choice can vary with search depth. The suite also checks transposed openings, the expected points cutoffs, special grades and mating scores for both sides. Both Italian Game positions with a possible Nxe5 are covered. For each native gesture the suite independently enumerates every successor and checks that only the intended trigger permits the move. An en passant counterexample must stay local. The simulator fixture receives actual opponent-turn taps and drags and models a declined capture, a disabled host queue, a forced mate and two Black recaptures. It checks both combined and separate position updates. On a device, check the host's red squares after Sent and check that only one move is queued. The launcher test moves the button across a pending gesture and checks that a stationary hold still toggles the assistant.

Start with the same Stockfish 18 source and NNUE networks as the iPhone build. Skip the clone if you already have this checkout. The first run compiles a native test library under `.theos/host-sf`. Run `tests/autoplay/host-engine.sh` again if you change the compiler or Stockfish sources.

```bash
git clone --depth 1 --branch sf_18 https://github.com/official-stockfish/Stockfish.git sf
make -C sf/src net
tests/autoplay/run.sh --engine
tests/autoplay/run.sh --engine 24 6 738217 tournament
tests/autoplay/run.sh --engine --compare 48 28198
```

For the [London sideline check](../docs/repertoire.md#london-replay), pass weighted FEN records on standard input to `tests/autoplay/run.sh --engine --sidelines`. Use `--deep` for the slower search comparison. The input generator uses public game files. The engine check itself runs offline.

The optional arguments are game count, search depth, random seed and mode. The default opponent mixes engine choices with random moves. `match` uses stronger replies. `tournament` also decodes the complete move record after each ply, periodically skips an observation to simulate a fast bot reply and varies timing settings.

The engine measures real search time. The player clock and gesture durations are simulated. `flags` counts expired clocks, including turns where the engine or gesture consumed the last fraction of a second. `flagged_with_wait` must stay at zero. The timing columns are mean seconds and move counts for forced, routine, normal, complex and critical positions. A seed fixes the random draws. Search results can still differ when the engine reaches a wall-time limit.

The separate `--compare` check generates positions with chess.js using a game count and seed. It compares all legal moves, reconstructed histories, both opening counters and one- and two-ply updates against the native rules. Five short cases cover special moves and repeated positions before the random games.

For a longer local run, use `tests/autoplay/run.sh --engine 144 10 7811 match`. A full overnight run uses `tests/autoplay/run.sh --engine 936 16 883942 tournament` and can take several hours on one CPU core.

## iPhone simulator

With Xcode and an installed iOS simulator runtime, run `tests/ios/run.sh` for the UIKit fixture. It creates a temporary iPhone simulator, renders the Dear ImGui menu into a Metal texture at three widths and checks real UIKit touch delivery on a test board. The menu fixture taps through the ImGui input queue, changes timing, saves a repertoire, and checks switching tabs, accent colors and reduced motion. The fast mode supplies deterministic suggestions and move validation.

For the full check, use the same Stockfish checkout as above, set `MAIA_PACKAGE` to an absolute path to the unpacked `maia3_5m.mlpackage`, then run `tests/ios/run.sh --engines`. This builds the production Stockfish bridge for the simulator and embeds the Core ML model. It exercises both colors, live clock changes during a search, a five-move opening with castling, the sixth move via taps and drag, and independent opponent predictions. Maia then plays through Black’s tenth move against Stockfish. The timer gains three seconds for three turns and then drops to check that increment detection switches off. See the [simulator workflow](../.github/workflows/autoplay-simulator.yml) for pinned inputs and the screenshots artifact.

## Device checks

The standalone simulator app cannot verify another app’s board, clock layout or signing. After signing the test IPA, use a bot game for these checks.

1. Enable Natural with a typical time of 7 seconds. Set Play my opening to 5. Try one game as each color. Confirm the assistant first plays on your sixth turn.
2. On a timed practice board, compare My clock with the visible player clock and try Above and Below. Verify a low clock removes the added pause. On an untimed board, check that Require a clock waits and Play once still works.
3. Touch a piece during the countdown. Confirm the ring disappears and the turn stays yours. Try Skip this turn, Resume turn, Take over now and a takeback.
4. Try Auto, Tap and Drag. Confirm the piece reaches the destination once. Switching apps, covering the board or pausing during a move should stop input.
5. Check the last confirmed move in settings. After the game, confirm Game review opens the recorded line in Lichess.
