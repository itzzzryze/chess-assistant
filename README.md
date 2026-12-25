# Chess Assistant

On-device chess move assistant for the Chess.com iOS app. It draws suggestions as arrows on the board, either the strongest move from a bundled Stockfish 18 or a human-like move from the Maia 3 neural network.

Live move suggestions and game recording run on-device. Tapping **Game review** opens Lichess with the recorded moves.

> [!IMPORTANT]
> Use engine assistance for bot practice and analysis. Chess.com prohibits outside assistance in games against other people. Using it there can lead to account closure.

## MenuMotion

Tap the floating button to open the [MenuMotion window](Menu/README.md). Drag the title to move it, drag either side or a bottom corner to resize it, and swipe inside a list to scroll. The menu remembers its size and position separately for portrait and landscape. Tap × or outside the window to close it. Drag the floating button to reposition it or long-press it to pause the assistant.

| Tab | Controls |
| --- | --- |
| Auto Play | Play once, manual opening moves, timing, clock and new games |
| Engines | Strength, opponent predictions, move gestures and alternate moves |
| Openings | Search, preview and save a repertoire for White and Black |
| Visuals | Hide overlays, master opacity and separate controls for board hints, button and alerts |
| Analysis | Move grades, accuracy, opening name, game review and copying a position or game |
| Config | Pause or resume, preferred settings, scale, color picker, search, Reduce Motion, logs and credits |

### Save a configuration

Use **Config → Save global config** to take a snapshot of all applied assistant settings on this device, including the opening repertoire, engine choices, Auto Play, display settings and both window layouts. Save or cancel pending opening edits first. Changes still autosave as you make them. **Load global config** restores the snapshot, including the assistant and Auto Play switches. Saving again replaces the snapshot.

**Menu scale** adjusts text and controls together. At larger zoom levels swipe vertically to reach the second group of controls. **Reset appearance** restores both window layouts, colors and zoom without changing your game settings.

## Auto Play for practice

### Pick an opening

Tap **♟ → Openings**. Choose **White**, search for a name or moves, and tap the opening to preview its main line. For Black, use the **vs** tabs to choose a separate defense for each of **1.e4**, **1.d4**, **1.c4** and **1.Nf3**. Tap **Save**, enable **Auto Play** and close settings. Pick **Engine choice** to clear just one selection.

For example, set **London System** as White, **Sicilian · Najdorf** against 1.e4 and **Slav Defense** against 1.d4. White opens with 1.d4 and usually follows with Bf4. As Black the assistant answers 1.e4 with c5 and 1.d4 with d5. The Najdorf needs White to play into the Open Sicilian. Other replies may lead to a different line.

- Choices persist between games and work with both Maia and Stockfish. Auto Play stays off until you enable it.
- The book recognizes exact positions and transpositions for up to ten moves per side. **Book** marks a stored reply.
- **Auto Play → Opening repertoire → Adapt to sidelines** is on by default when you select an opening. After an unfamiliar reply, Stockfish 18 checks whether a development move from your chosen setup still works. **Setup** marks these moves. With the switch off, an unknown position goes straight to the configured engine. Unassigned defenses and unknown first moves as Black also use that engine.
- **Second choice** applies only to engine moves. **Forced moves only**, clock requirements, manual skips and pauses still apply.
- Saving a repertoire turns off **Play my opening** so the assistant can move immediately. You can turn it back on for manual moves first. The book can resume if the resulting position matches.

The [offline repertoire](docs/repertoire.md) includes 18 White openings and 34 Black defenses.

### Play the first moves yourself

Enable **Play my opening** in Auto Play. The first setting is five moves. As White, play through White’s fifth move. Auto Play waits for Black’s reply and starts on White’s sixth move. As Black, it starts on Black’s sixth move. You can set 1–40 moves, turn on **Hide opening hints** to practice without arrows or scores, or tap **Take over now** to end the opening early for this game.

### Timing

- **Natural** uses **Typical think time** as a guide. Forced replies and straightforward recaptures are quick. Close choices, risky sacrifices and tough defenses can earn a longer think. Stockfish compares the top evaluations and tracks changes to its preferred move. Maia considers how spread out its move probabilities are. Search time counts toward the pause.
- **Fixed** waits after the suggestion is ready. Optional jitter appears below the delay slider. An upgrade keeps the old fixed delay. Select Natural to try the new timing.
- Both controls go from **0 to 120 seconds**. Use the slider for large changes and **− / +** for an exact value. Zero skips the added delay. Engine work and the gesture still take time.
- As you move the slider, **Natural** previews routine and critical think times, including engine time. When the clock allows, it also shows an example of a longer think. Obvious replies skip this extra pause.

### Your clock

**My clock → Auto** looks for a visible clock on your side of the board. The settings show the reading and which side it came from. Check it against your timer. Pick **Below** or **Above** if needed, or **Off** to ignore clocks. The app can read supported labels, text layers and accessibility values. An image-only timer may be unavailable.

Both modes shorten waits as time runs down. Stockfish can finish a search early when the clock drops. **My clock → Skip delays at or below** lets you choose 5, 10, 15 or 30 seconds. A zero reading stops the move. If the timer disappears mid-turn, the last reading counts down. If a new turn starts without a reading, a confirmed move with 60 seconds or less left can still limit that next turn’s wait. This fallback cannot establish that time ran out or satisfy **Require a clock**, which waits for a new reading each turn.

**Natural** reduces even short custom waits under pressure. A normal example in 3+2 with a recognized increment and the default settings has a median target of 5.20 seconds at 3:00, 2.30 at 1:00 and 0.74 at 0:18. This includes search time. Device latency and the gesture can take extra time. See the [blitz and bullet measurements](docs/blitz-practice.md).

On increment clocks, **Natural** can use a portion of the time gained after each move. Look for **Increment** beside the clock after three consistent gains on confirmed moves. If the gains stop, Auto Play goes back to budgeting from the remaining time alone. A clock correction can shorten a pending wait but never extend it.

**Natural** compares the current clock with the first reading it saw in this game. That first reading is an estimate of the starting time if you joined midgame. It also accounts for the game phase, estimated increment and your low-time setting. With enough time, eligible decisions have a 5–20% chance of a longer think, weighted toward close evaluations and changes in the engine's first choice. The chance is drawn once per decision. Missing or tight clocks disable the extra pause.

**Opening familiarity and difficult moves.** Natural timing recognizes 1,534 quiet position–move pairs from the Lichess openings catalogue. A new move in a familiar position can still need calculation. A late change in Stockfish's first choice, a single saving defense or a large material offer can outweigh the opening shortcut. Multiple ways to recapture get a separate assessment. In rapid games with ample time, an exceptional decision can take a minute. A costly turn reduces the chance of another long pause on the next turn.

The configured engine rating modestly adjusts familiar openings and the length of difficult decisions. The app does not fetch account ratings. For measurements across time controls, rating bands and titled games, see the [timing study and test plan](docs/practice-timing.md).

### Safe premoves

Turn on **Auto Play → Timing → Natural → Safe premoves** for bot practice. It starts off. While the opponent is thinking, the assistant can prepare a mate in one or an only legal reply after a forced move. For an ordinary recapture, the opponent must have just one legal capture on that square. You can have several defenders. The assistant considers the best retake in Stockfish’s top three that passes a material exchange check and stays within 0.35 pawns of the best move. It preserves forced mates. A short search can still overlook tactics.

Stockfish first predicts the opponent’s move independently of the visible arrows. During the first ten moves it considers only the top two choices, with a maximum gap of 0.18 pawns for the second choice. Later it considers up to three, allowing 0.48 and 0.36 pawns for the second and third choices. It skips losing material exchanges and checks the highest-ranked capture first. A forced opponent move bypasses this filter.

Natural timing treats a stable queen-for-queen capture with a legal retake, or a clear queen recapture, as routine through move 12, even in check. Risky exchanges and late engine changes still receive the usual analysis. Fixed delays are unchanged.

Enable premoves in the host app too. During the opponent’s turn, the assistant checks that the same gesture would be illegal after **every other legal opponent move**. It sends at most one qualifying reply per turn. Automatic and Drag use a continuous drag. Tap sends two taps. Other prepared responses stay local. Manual openings, repertoire choices, forced-only mode and touches take priority before submission.

- **Plan** means a local reply is available.
- **Sending** means the gesture is in progress.
- **Sent** means the gesture reached the board. Look for the host’s red squares to confirm acceptance. You can cancel an accepted premove on the board using the host’s own controls. Pausing the assistant cannot retract a gesture already sent.

If the host reports the expected capture alone, the assistant allows 350 ms for the queued reply to appear, then reads the board again before attempting a fallback. If both moves arrive together, the final position confirms the premove immediately. A different opponent move uses a matching local reply or the normal engine. Opponent predictions can stay off.

### Auto new game

Open **♟** and enable **Auto new game** to queue another game at the time control shown on the result screen. It defaults to off and works with Auto Play off. For example, **Neue 3 + 2** queues another 3+2 game. Tap **Cancel** during the three-second countdown to stay on the result screen.

Keep the assistant active in the foreground. It uses the app’s own **New game** button on the standard and ad-supported live result screens, including games canceled before the first move. It also recognizes the English and German layouts with a timed button alongside **Rematch** or below an aborted-game heading. If the app loses focus or the time control changes, the countdown restarts once the button is ready. A rendered button can be rebuilt in place without restarting the countdown if the same result and control are still visible. Tapping **Cancel** stays on that result. If a control is temporarily unavailable the assistant checks twice more. Once it sends an action it stops retrying. The **Debug Log** records queue status under **Auto new game**.

### Staying in control

When a game result has no standard controls, the assistant checks accessibility labels. If a sheet covers the board, it can also recognize the result and time-control text with Apple Vision. Frames stay in memory on the device. If the new-game action is unavailable, tap **New game** yourself.

- Touch the board or tap **Skip this turn** to play the current move yourself. If your finger is already down when your turn starts, the move stays yours. **Resume turn** re-enables it. **Play once** uses the current suggestion without changing your opening or enabling continuous play.
- Auto Play keeps the display awake while the assistant is enabled and the app is in the foreground. Pausing the assistant, disabling Auto Play or leaving the app releases its hold on auto-lock.
- After switching apps or unlocking the phone, Auto Play waits for a fresh position and checks whose turn it is. Time already spent counts toward the original delay. A manual skip stays in effect. Opening settings pauses pending input. Dragging the floating button keeps board focus. Hold it still and release to pause the assistant.
- At game start the assistant waits for the board to settle and checks again between selection and placement. If the layout shifts before the destination is reached, **Automatic** can try one drag after verifying the same position again. A genuine change of turn, a covered square or a manual touch blocks that retry.
- **Move gesture** includes a countdown ring, **Forced moves only** and **Second choice**. The last confirmed move shows its elapsed time and difficulty.
- **Move gesture → Auto** tries two taps. If the same position is observed again after delivery, it can retry once with a drag. A confirmed retry makes drag the preference for that game. Choose **Drag** directly if your board only selects the piece. **Tap** disables retries.
- If the board opens midgame without move history, the assistant may need one legal move to confirm the turn. For promotion, Auto Play follows the engine's choice, including underpromotions. It recognizes labeled buttons and the centered four-piece picker. If the picker is incomplete or covered, the assistant leaves the choice to you.

## Opponent predictions

In the ♟ menu, turn on **Engines → Opponent predictions → Show on opponent’s turn**. Choose Stockfish 18 for its strongest candidates or Maia for likely human replies, then select one, two, or three moves. Orange arrows appear on the opponent’s turn. Stockfish labels show rank and Maia labels show move probability. Stockfish searches at full strength to depth 12. Maia uses the current rating within its supported range. Your own engine and arrow count are selected separately.

## Game review

After a match, open **♟ → Analysis → Game review**. The Lichess analysis board opens at the start of the game with the moves loaded, ready to replay. Use Lichess’s engine toggle to evaluate a position. The assistant retains the latest recording on the device so you can open it after leaving the match.

If a board supplies only position snapshots, the assistant reconstructs the moves and checks that every position connects legally. An incomplete history produces a message. For games that exceed Lichess’s link length limit, the button offers to copy the entire PGN and open Lichess for pasting.

## Changes in v2.5.5

Display now keeps the thickness buttons at full height. Set Eval Label Opacity from 0% to 100% to fade the score and its background independently of the arrow, or switch off Eval Labels.

## Changes in v2.5.4

In **Visuals**, **Hide overlays** hides the assistant’s in-game visuals without changing the saved levels. **Master opacity** scales all levels together. For example, 50% master and a 40% premove indicator give a 20% indicator. **Reset opacity** restores the original levels and turns off Hide overlays. The settings menu stays readable. Tap the floating button’s usual spot to reopen it, even at zero opacity.

Set each level from 0% to 100%. The evaluation bar, move grades, arrows and labels for each side, floating button, result, premove caption, timer ring, new game banner and notices have separate controls. Save global config includes these settings.

Hiding the countdown leaves Auto new game running. Tap the game screen during the countdown to cancel. Native board highlights and matchmaking screens belong to Chess.com and remain visible. These opacity settings affect normal display.

**Visuals → Capture privacy** is a separate, experimental switch that starts off. It attempts to exclude assistant visuals from screenshots and recordings while keeping them on the phone. The result depends on undocumented iOS behavior and may include blank areas or visible overlays. Test privately before sharing. If the menu becomes unreadable, close it or relaunch and hold the floating button for three seconds to disable capture privacy. See the [device checklist and limitations](docs/ios27-capture-options.md).

## Changes in v2.5.3

- With Move Analysis enabled, the settings panel updates your accuracy and move grade as soon as the engine finishes evaluating your move.
- Resuming from the menu or floating button immediately analyzes the current position. You can pause on your turn and get a new arrow before you move.
- The IPA links the assistant library once, fixing the immediate launch crash reported on iOS 27.2.1. The engines now load on demand.

The fork maintainer tested these fixes on iOS 27.2.1 with Chess.com 4.10.22.

## Features

Stockfish 18 uses embedded NNUE networks and a configurable strength. Maia 3 runs on Core ML and ranks moves by their likelihood at the selected rating.

- ELO slider from 400 to 3500, mapped to search depth plus skill level and UCI_LimitStrength
- Up to 3 candidate arrows, each labeled with its own eval
- The evaluation strip and floating button use full-strength Stockfish 18 for the current board on both turns, even with Maia selected or opponent predictions and move ratings disabled. A quick search runs first. If the position stays current, a second search can refine the score up to depth 18. Both searches are time limited. Moving to a new position clears the previous score.
- Both displays show the score or win percentage from White’s perspective. **M2** means White can mate in two moves and **−M1** means Black can mate in one. The number beside Chess.com’s captured pieces is a separate material count. Positive favors White and negative favors Black. The strip sits above the board or below it if space is tight. The button shows **WIN**, **LOSS**, **DRAW** or **ABORT** on recognized English and German result screens.
- Move Analysis marks the latest move by either side with the app’s own icons. Accuracy and the breakdown in settings count only your moves. Book moves, forced replies and moves with a cached score can show a badge as soon as the position changes. Other moves use a short Stockfish search. Set **Analysis → Review rating** to your own playing strength to grade both sides independently of the engine strength. Auto follows the configured engine rating. See [how local grades work](docs/move-grades.md) for the expected points bands and differences from Chess.com Game Review.
- Auto Play with clock-aware timing, a selectable opening repertoire, manual openings and per-turn overrides
- Long-press the floating ♟ button to pause or resume the assistant right away
- Live detection of about 40 openings, including the Ruy Lopez, Najdorf, Caro-Kann and Queen's Gambit, shown in the panel
- One tap copies the current FEN to your clipboard
- Accuracy stats, move grades and opening tracking reset when a game ends, detected on-device from checkmate or stalemate
- Arrow styling: color by eval or solid green, thin to thick shafts, adjustable opacity
- A ⚡ preset for Elo 1000 with Maia on and Auto Play off

Puzzles support analysis. Auto Play stays off in puzzles.

## Install

### iPhone IPA

Open the [latest release](https://github.com/itzzzryze/chess-assistant/releases/latest) and check the iPhone build notes for the matching IPA. Sign the file with your developer certificate and install it using your usual sideloading tool. It includes Chess.com 4.10.22 and the assistant.

Developers can also use a successful [Auto Play iPhone test build](https://github.com/itzzzryze/chess-assistant/actions/workflows/autoplay-test-build.yml). Check the commit before downloading the artifact. The [v2.5.5 IPA](https://github.com/itzzzryze/chess-assistant/releases/tag/v2.5.5) is the packaging base and predates these practice controls.

### Jailbroken (rootless)

Install the arm64 `.deb` from the same release with Sileo or Zebra, then respring and open Chess.com.

## Usage

1. Open Chess.com and start a bot game.
2. Tap the floating ♟ button to open the settings panel. Long-press it to pause or resume instantly.
3. Choose your rating, engine and practice settings.
4. When it is your turn, follow the arrows or let Auto Play make the move.

Debug Log in the panel shows recent events such as FEN detection, engine responses and which hooks installed. FEN copies the current position.

## Testing

[Run the local checks](tests/README.md) for timing, clock selection, board gestures, engine results, opening handoff and Lichess review. The simulator tests use a practice board in a standalone app.

## Building

The native build requires [Theos](https://theos.dev) with the iOS SDK.

```bash
# clone Stockfish and fetch its NNUE nets
git clone --depth 1 --branch sf_18 https://github.com/official-stockfish/Stockfish.git sf
cd sf/src && make net && cd ../..

# cross-compile Stockfish for iOS arm64 into a static lib
cd sf/src
SDK=$(xcrun -sdk iphoneos --show-sdk-path)
CXX=$(xcrun -sdk iphoneos -f clang++)
for f in $(find . -name '*.cpp' ! -path './universal/*' ! -name main.cpp); do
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
| `AutoPlay/` | Player clock, opening state, pacing and touch delivery |
| `Menu/` | Dear ImGui, Metal renderer, MenuMotion controls and fonts |
| `engine.mm` | Serial search queue and live time limits |
| `StockfishBridge.cpp` | Stockfish 18 integration, legal moves and validated position history |
| `maia.mm` | Maia 3 CoreML inference wrapper |
| `web/` | Landing page / repo site |
| `Makefile` | Theos tweak build (`com.chess.assistant`, rootless) |
| `.github/workflows/` | CI: builds libstockfish.a + .deb, publishes releases & apt repo |

## Credits

- @itzzzryze maintains this fork and tested the iOS fixes. [GitHub](https://github.com/itzzzryze)
- Made by @epicccccc ([YouTube](https://youtube.com/@epicccccc), Discord: `itzzace.`)
- Yousseif ([usif-x](https://github.com/usif-x)) upgraded the engine to Stockfish 18 and added Auto Play with human-like timing and puzzle solving, quick pause, opening detection, Copy FEN, auto stats reset and other tweak updates
- [Stockfish](https://stockfishchess.org), the GPL v3 chess engine
- [chess.js 1.4.0](https://github.com/jhlywa/chess.js/tree/v1.4.0), BSD-2-Clause, exports recorded moves as PGN for Lichess
- [Maia 3](https://github.com/CSSLab/maia3), human-like chess AI

Licensed under GPL v3 where applicable, because of the Stockfish linkage.
