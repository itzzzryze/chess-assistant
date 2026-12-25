# Practice opening repertoire

The picker uses a local, deterministic book. It makes no requests during play. The separate timing catalogue in `AutoPlay/OpeningKeys.inc` still describes familiarity for the timing model.

| Choice | Openings |
| --- | --- |
| White, 1.e4 | Italian, Ruy López, Scotch, Vienna, King's Gambit, Four Knights, Evans Gambit |
| White, 1.d4 | London, Jobava London, Queen's Gambit, Catalan, Colle, Trompowsky |
| White, other | English, Réti, King's Indian Attack, Bird, Nimzo-Larsen |
| Black against 1.e4 | Classical Sicilian, Najdorf, Dragon, Sveshnikov, Taimanov, Caro-Kann, French, Scandinavian, Pirc, Modern, Alekhine, Open Game, Petrov, Philidor |
| Black against 1.d4 | Queen's Gambit Declined and Accepted, Slav, Semi-Slav, King's Indian, Grünfeld, Nimzo-Indian, Queen's Indian, Bogo-Indian, Modern Benoni, Benko, Dutch |
| Black against 1.c4 | Symmetrical English, Reversed Sicilian, Anglo-Indian, Anglo-Slav |
| Black against 1.Nf3 | Classical, Indian, Sicilian, Slav |

## Book construction

The main lines, additional replies and shared responses are in [repertoire.txt](../scripts/repertoire.txt). Preference IDs need to remain stable. The first declared move at a position takes priority. The builder uses the bundled chess.js to replay SAN, then extends reachable branches using the [Lichess opening catalogue](https://github.com/lichess-org/chess-openings/tree/48a8c0e733facfdc9a3723fe882e51ec28014074) (CC0). Extensions share the first three plies of a White line or first two of a Black line. A candidate needs support from at least two catalogue entries. Entries labeled as traps, dubious lines or refutations are excluded from this step. Catalogue counts describe named variations. They do not measure popularity or playing strength.

Each position includes piece placement, turn, castling rights and any relevant en passant target. The device ignores move counters for matching but limits book play to the opening. It checks each reply again with Stockfish before passing it to the normal move scheduler. An exact match can rejoin the opening after a transposition. Black's chosen defense stays tied to White's observed first move.

## Playing a sideline

The 52 choices have 1,647 stored replies. The London System has 82, including continuations after 1.d4 d5 2.Bf4 Nf6 3.e3 Nc6. A position outside the book can still fit the plan. Enable **Adapt to sidelines** in **Auto Play → Opening repertoire** to try this locally. The setting is included in global configurations.

1. A stored reply takes precedence. Manual opening moves, skips and **Forced moves only** retain their existing priority.
2. [OpeningPlan.h](../AutoPlay/OpeningPlan.h) proposes development goals for systems such as the London, Jobava, Colle, Italian, Slav and King's Indian. For example, a harmless flank move can leave Bf4, e3, Nf3 and c3 available. An attack on b2 or the bishop on f4 can require a different reply. For line-based openings the fallback requires the same friendly formation, material count, castling rights, en passant state and central pawns, with at most four changed squares. It only borrows quiet moves.
3. [Stockfish 18](../StockfishBridge.cpp) filters illegal moves and unfavorable immediate exchanges. For a quiet move it also checks whether the opponent can gain material on another square. It checks the strongest unrestricted reply, then compares up to four candidates against that alternative. A setup move must lead the unrestricted search or finish within 0.35 pawns in a complete comparison at depth seven or higher. These short searches can miss tactics.
4. The check runs through move ten with at least 26 pieces. It skips check, forced moves, immediate mates and clocks within two seconds of the emergency threshold. The search target is 90 ms, reduced to 45 ms below 25 seconds. If no setup qualifies, the usual player engine takes over. The next position can rejoin the opening.

**Book** and **Setup** distinguish the two paths. Turning the switch off restores exact book matching alone. The opening selector never downloads games or reads account information.

## Regenerate and verify

Run from the repository root with Node.js. The generator verifies SHA-256 hashes for all five source files. The engine tests need the [host Stockfish build](../tests/autoplay/host-engine.sh).

```sh
dir=$(mktemp -d)
rev=48a8c0e733facfdc9a3723fe882e51ec28014074
for part in a b c d e; do
    curl -fsSL "https://raw.githubusercontent.com/lichess-org/chess-openings/$rev/$part.tsv" -o "$dir/$part.tsv"
done
node scripts/repertoire.cjs "$dir" > "$dir/Repertoire.inc" && cp "$dir/Repertoire.inc" AutoPlay/Repertoire.inc
tests/autoplay/run.sh --engine
```

The test checks every compiled position and reply, and exercises move-one selection, variations, deviations and invalid preferences. The UIKit suite in `tests/ios/run.sh --engines` checks the picker, persistence and both board orientations on a simulated board.

### London replay

The [timing samples](blitz-practice.md) also provide a separate opening check. Take the five online months from July to November 2026. Include rated London System games with at least six annotated plies in one of the seven controls. Exclude Jobava, BOT titles, custom starts and unusual terminations. Replay the first 20 plies and keep each distinct White position from moves 2 through 10, ignoring counters. This gives **20,010 positions and 38,893 visits in 4,352 games**. The first move is always a known book move and is excluded from coverage.

The replay checks every chosen move for legality. It also includes positions where White has already abandoned the usual setup. The reported visits weight each position by its frequency in the sample. They do not measure games completed entirely in the chosen repertoire. The time limit, hardware and Stockfish's search history can change the number of setup moves.

Use the same cache as the timing study, or point the sampler at an empty directory for a fresh download of the five ranges. The optional generator uses the Python package `chess` (tested with 2.0.0). The app has no Python dependency.

```sh
study=$(mktemp -d)
python3 scripts/sample-london.py "$study" > "$study/positions.txt"
tests/autoplay/run.sh --engine --sidelines < "$study/positions.txt"
tail -1000 "$study/positions.txt" | tests/autoplay/run.sh --engine --sidelines --deep
```

The deep check compares a second search up to depth 13 with a search after the selected move up to depth 12, limited to 160 and 150 ms respectively. In one run on the last 1,000 positions in the seeded order, 508 used a setup, two used a stored reply and 490 fell back to the player engine. Of the 508 setups, 22 showed a gap greater than 0.45 pawns in that later search. The production comparison uses the same root and depth with a 0.35-pawn threshold. A later search can still disagree.
