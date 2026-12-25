# How the remaining clock changes practice timing

The [first study](practice-timing.md) focused on clocks with substantial time left. This follow-up measured 38,352,370 move times from **591,348 additional rated games** in a different set of months. It also measured 165,453 moves by grandmasters in 2,776 separate tournament broadcasts.

## What changed at 18 seconds?

The comparison below uses moves 21 through 40 and excludes immediate recaptures. The time shown is the mean in seconds, including moves that took less than the one-second clock resolution. The first period covers January 2025 through June 2026. The check uses July through November 2026.

| Clock | Time left | First period | Check | Moves in check |
|---|---|---:|---:|---:|
| 3+0 | 61–90 s | 4.658 | 4.676 | 159,638 |
| 3+0 | 16–20 s | 2.493 | 2.492 | 12,781 |
| 3+2 | 61–90 s | 7.518 | 7.404 | 53,121 |
| 3+2 | 16–20 s | 4.108 | 4.149 | 9,406 |
| 1+0 | 31–45 s | 1.973 | 1.984 | 183,854 |
| 1+0 | 16–20 s | 1.765 | 1.775 | 120,301 |

With 16–20 seconds left, the mean in the check was 53% of the comparison window in 3+0, 56% in 3+2 and 89% in 1+0. A minute of starting time makes 18 seconds a much larger fraction of the game.

### A second comparison within games

For each side of a game, require at least two eligible moves per window. Average that side's times separately for each window, then give each paired side the same weight. In the five check months, the side played faster in the low window in 98.26% of 2,643 pairs in 3+0, 96.48% of 1,081 in 3+2 and 71.12% of 18,260 in 1+0. The figure for GM sides in 3+2 broadcasts was 96.52% of 316 pairs.

This comparison selects players who spent enough time to reach both windows in 20 moves. A long think in the first window can itself put a player in the second. Position difficulty, the order of the windows and players appearing in multiple games also affect the results. Treat the [paired figures](timing/pressure-paired.csv) as a cross-check on direction. The broader sample above guides the curve.

## Practice deadlines

**Natural** scales its ordinary target by the square root of the usable clock divided by one quarter of the starting clock. The denominator stays between 15 and 90 seconds. The scale tops out at one. Usable time excludes the selected emergency threshold and gives partial credit for a verified increment near that threshold. Long extensions are disabled once the scale drops below 0.85.

An independent cap reserves time for future moves and touches. Both constraints can only shorten an existing deadline. A timer that is redrawn partway through the turn cannot restart the wait. Under pressure, the player search gets priority over grading and the second evaluation pass. Time queued behind other Stockfish work also counts toward its search limit.

These are median targets in seconds for the same normal move on move 20 at the default five-second pace, with a five-second emergency threshold. Each example uses 100,000 samples and assumes the increment has been recognized.

| Clock | 3:00 left | 1:00 left | 0:18 left | 0:05 left |
|---|---:|---:|---:|---:|
| 3+0 | 4.13 | — | 0.12 | 0 |
| 3+2 | 5.20 | 2.30 | 0.74 | 0 |
| 5+0 | — | — | 0.09 | 0 |
| 5+3 | — | — | 0.83 | 0 |
| 1+0 | — | — | 0.21 | 0 |
| 2+1 | — | — | 0.51 | 0 |

The clock reserve deliberately makes these targets shorter than the raw game means. The targets include analysis, with no added wait if the engine has already used the available time. Gesture delivery, slow searches and waiting for a verified position can still take longer. A zero target means no added delay. A confirmed zero on the player's clock stops input.

## Data and reproduction

| Online control | Games | Usable move times |
|---|---:|---:|
| 3+0 | 135,264 | 9,244,709 |
| 3+2 | 65,602 | 4,231,131 |
| 5+0 | 95,401 | 6,325,824 |
| 5+3 | 37,820 | 2,376,502 |
| 1+0 | 203,992 | 12,847,974 |
| 1+1 | 3,353 | 213,703 |
| 2+1 | 49,916 | 3,112,527 |

The online sample includes 334,087 blitz games and 257,261 bullet games. **369 of these games** contained a measured move by a GM, including 246 bullet games and 123 blitz games. Only 14,810 online moves are tagged GM, so the [aggregate tables](timing/pressure.csv) also show GM moves from separate broadcasts. Those include 2,698 games at 3+2, 55 at 5+0 and 23 at 5+3. Comparing online play with tournament broadcasts has limits. The clocks, opponents and playing conditions differ.

The source is the [Lichess open database](https://database.lichess.org/). Online games are CC0. The GM broadcast rows in the two CSV files are aggregates adapted from Lichess broadcasts under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), shared under the same license. The [manifest](timing/pressure-slices.txt) lists the archive month, compressed byte start, length, offset to the first Zstandard frame and SHA-256 for each sample. It covers nine complete broadcast months and a 12 MiB range per online month. Online range starts rotate through 23 parts of the monthly archive using the midpoint of part `(11 × month_index) mod 23`, with January 2025 at index zero. Contiguous windows are susceptible to event and time-of-day biases.

The parser checks game identity, result, standard starting position, clock annotations and time control. It skips games with a BOT title, incomplete records, outlying initial clocks and duplicate game URLs. Online games must be rated with normal or time-forfeit termination. For each side, skip its first move and compute elapsed seconds as that side's previous reading plus increment minus the new reading. Skip impossible deltas. A recapture means successive SAN captures on the same square. There is no engine evaluation of these games. Broadcast rows include only turns by a side tagged GM. The `games_in_control` count repeats across rows. The GM, opening, phase and recapture groups overlap the all-move group.

Run from the repository root with Python 3.9+, curl, zstd and a C++17 compiler. The cache uses about 433 MiB. No database or player data ships with the app.

```sh
study=$(mktemp -d)
python3 tests/study-pressure.py
python3 scripts/study-pressure.py "$study" --pairs "$study/paired.csv" > "$study/all.csv"
cmp "$study/all.csv" docs/timing/pressure.csv
cmp "$study/paired.csv" docs/timing/pressure-paired.csv
c++ -O2 -std=c++17 scripts/measure-practice-time.cpp -o "$study/targets"
"$study/targets"
```
