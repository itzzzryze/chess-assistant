# How much time should a practice move get?

## Design plan

The first question is whether thinking longer could change the decision. An immediate checkmate needs very little time. A quiet move that is the only way to avoid losing the game can deserve a substantial share of the clock. A high engine rank alone says little about either case.

1. **Establish a baseline.** Keep the existing five-second typical setting. Measure clock deltas by time control and phase. Compare medians with the 95th and 99th percentiles. Keep clock precision, selection bias and the difference between planning and completed moves visible.
2. **Separate familiarity from move number.** Recognize an exact opening position and the actual proposed continuation. Transpositions should work. A London bishop move does not make the rest of the game routine. Leave early checks, captures and material offers available for calculation.
3. **Identify easy replies.** Prioritize a single legal move and immediate mate. Give safe, straightforward recaptures and familiar quiet development short budgets. Distinguish multiple ways to recapture. A check, risky exchange, unstable search or only defense can override familiarity.
4. **Identify consequential choices.** Track whether the engine changed its mind late, how many alternatives are credible, whether only one move saves the game and how much material is exposed. A static exchange loss warns of material risk. Establishing soundness requires further analysis. Close quiet alternatives without tactical evidence should rarely dominate the clock.
5. **Allocate time from the actual clock.** Account for elapsed search, estimated moves remaining, the first available clock reading, observed increment and emergency reserve. Use the same planned deadline across polls. Never lengthen an existing wait on a clock correction. Leave Fixed, zero delay, Play once and manual control intact.
6. **Reserve the longest pauses.** Use a single draw for extension eligibility. Allow a minute for exceptionally demanding decisions with ample rapid or longer time. Avoid minute-long pauses in a three-minute game. Charge the real cost of the previous long think before granting another one.
7. **Make the choice inspectable.** Show the reason after a confirmed move and keep the preview consistent with the scheduling code. Preserve the existing menu.
8. **Challenge the implementation.** Check actual legal positions, clock corrections, missing clocks, transpositions, tactical exceptions, promotions, early handoff and a range of clock speeds. Simulate full games and check the iPhone build. Distinguish synthetic deadlines from real gesture latency. Keep the release separate from the test build.

## Research and evidence

[Sigman et al. (2010)](https://doi.org/10.3389/fnins.2010.00060) found long-tailed timing distributions that changed across game phases. Times on neighboring decisions were correlated. This argues against drawing the same random delay independently on every move. It does not specify a particular cooldown.

[Russek et al. (2025)](https://doi.org/10.1111/cogs.70119) studied more than 12 million games and found that players spent more time where additional computation was more beneficial. Changes in the leading move are an available proxy for that benefit. Search depth and evaluation gaps are imperfect proxies for human perception.

## Original clock data

The original study below measured positions with substantial time remaining. The [blitz and bullet follow-up](blitz-practice.md) covers 18 seconds left, time pressure across controls and a separate GM sample.

I measured 36,343,029 move times from 1,062,749 online games and 205,040 GM move times from 9,404 broadcast games. The GM figures include only moves by the side tagged GM. The online rating bands include players without a title tag. Ratings cannot determine who plays casually. Lichess ratings, engine settings and FIDE titles measure different things.

The main 3+2 result is how similar the typical middlegame move looks across online rating bands. The groups differ more in opening speed and the slow end of the distribution. GM tournament clocks show more time on hard decisions. The event, opponents, clock hardware and playing environment also differ, so attributing that difference entirely to skill would be a mistake.

### Ratings in 3+2

Times are seconds. The first three timing columns are medians. P95 and P99 describe other middlegame moves. P95 is the time by which 95% of those decisions were played.

| Group | Opening | Recapture | Other middlegame | P95 | P99 | Other moves sampled |
|---|---:|---:|---:|---:|---:|---:|
| Under 1200 | 2 | 2 | 5 | 21 | 35 | 203,837 |
| 1200-1599 | 2 | 2 | 5 | 21 | 36 | 586,181 |
| 1600-1999 | 1 | 2 | 5 | 23 | 39 | 765,593 |
| 2000-2299 | 1 | 2 | 5 | 25 | 44 | 297,630 |
| 2300+ | 1 | 2 | 5 | 27 | 49 | 56,628 |
| GM | 1 | 2 | 7 | 35 | 55 | 47,924 |

I checked the 2024 slice separately. The 3+2 middlegame P95 for under 1200 and 2300+ was 21 and 28 seconds, compared with 21 and 27 in 2022–23. Both medians stayed at five seconds. This checks the direction of the pattern across years. It does not validate any particular multiplier.

### Time controls

The first three timing columns show median / P95. The final two refer to other middlegame moves. A full minute was uncommon in blitz. The public data contains distractions, network delays and premoves. It cannot tell us whether a particular player saw a sacrifice.

| Group | Control | Games | Opening | Recapture | Other middlegame | P99 | At least 60 s |
|---|---|---:|---:|---:|---:|---:|---:|
| Online | 1+0 | 307,853 | 1 / 2 | 1 / 3 | 2 / 5 | 9 | 0.00% |
| Online | 2+1 | 78,752 | 1 / 5 | 2 / 7 | 4 / 15 | 25 | 0.02% |
| Online | 3+0 | 217,441 | 1 / 5 | 1 / 6 | 3 / 14 | 24 | 0.03% |
| Online | 3+2 | 91,867 | 2 / 8 | 2 / 10 | 5 / 23 | 39 | 0.20% |
| Online | 5+0 | 162,763 | 2 / 9 | 2 / 9 | 5 / 21 | 35 | 0.15% |
| Online | 5+3 | 57,605 | 2 / 15 | 2 / 14 | 8 / 33 | 57 | 0.88% |
| Online | 10+0 | 114,509 | 2 / 15 | 2 / 14 | 7 / 34 | 61 | 1.10% |
| Online | 10+5 | 24,909 | 4 / 24 | 3 / 21 | 10 / 51 | 92 | 3.46% |
| Online | 15+10 | 6,731 | 5 / 37 | 4 / 34 | 15 / 78 | 141 | 8.82% |
| Online | 15+15 | 319 | 4 / 34 | 4 / 30 | 14 / 82 | 156 | 9.16% |
| GM | 3+2 | 3,584 | 1 / 9 | 2 / 15 | 7 / 35 | 55 | 0.75% |
| GM | 10+5 | 206 | 2 / 21 | 3 / 31 | 15 / 101 | 169 | 12.74% |
| GM | 15+10 | 2,898 | 3 / 37 | 2 / 72 | 30 / 185 | 303 | 30.08% |
| GM | 90+30 | 2,716 | 11 / 193 | 11 / 309 | 139 / 914 | 1506 | 67.15% |

### Opening families in 3+2

The family comparison covers both colors on moves 2–6. In the narrower London setup sample, the 5,163 online White decisions had a one-second median and a five-second P95. The 174 GM decisions had a two-second median and a seven-second P95. A single London multiplier would miss the specific move, side and tactical context.

| Family | Online moves | Online median / P95 | GM moves | GM median / P95 |
|---|---:|---:|---:|---:|
| Caro Kann | 53,596 | 1 / 7 | 949 | 1 / 6 |
| English | 29,662 | 1 / 7 | 1,953 | 2 / 10 |
| French | 54,743 | 1 / 8 | 934 | 1 / 8 |
| Grünfeld | 3,619 | 1 / 6 | 312 | 1 / 6 |
| Italian | 54,195 | 2 / 9 | 1,465 | 1 / 6 |
| King’s Indian | 13,934 | 1 / 5 | 900 | 1 / 4 |
| London | 14,527 | 2 / 7 | 479 | 2 / 11 |
| Nimzo Indian | 4,696 | 1 / 8 | 718 | 1 / 8 |
| Petrov | 17,688 | 2 / 12 | 235 | 1 / 5 |
| Pirc | 8,588 | 2 / 8 | 209 | 1 / 8 |
| Queen’s Gambit | 48,540 | 2 / 8 | 2,285 | 1 / 7 |
| Scandinavian | 37,833 | 2 / 8 | 275 | 1 / 11 |
| Scotch | 27,301 | 2 / 10 | 315 | 2 / 11 |
| Sicilian | 123,949 | 1 / 7 | 5,130 | 1 / 8 |
| Slav | 12,403 | 2 / 8 | 394 | 1 / 7 |
| Spanish | 26,976 | 2 / 8 | 1,507 | 1 / 7 |

## What the practice scheduler uses

- **Familiar moves.** The offline index contains 1,534 quiet position–move pairs from the [Lichess opening catalogue](https://github.com/lichess-org/chess-openings/tree/48a8c0e733facfdc9a3723fe882e51ec28014074) (CC0). It includes continuations found in at least three catalogue lines plus the main London setup. The first four FEN fields and proposed UCI move identify a pair. This supports transpositions. The index never selects a move. A line count represents catalogue coverage, not player familiarity.
- **Tactics.** A clear recapture can lose its shortcut when another piece can take, a king is in check, promotion is involved or the engine changed its leader late. A static exchange loss above two pawn units raises the stakes. An unstable leader after depth eight within the final three depths is another warning. Maia uses its policy distribution. Neither engine needs a second search for this timing policy.
- **Budget.** A reference horizon of 40 decisions in the opening, 30 in the middlegame and 20 with eight or fewer pieces converts the clock into time per decision. Half the estimated increment contributes to the stretch for generous clocks. The actual deadline also respects emergency reserves, elapsed search time and the user's pace setting. Natural timing can spend up to 15.5% of the spendable clock on an extended turn. A move consuming at least ten seconds and 4.5% of the starting clock suppresses the extreme tail on the next turn. The user can set no added delay.
- **Rating.** Use the selected engine rating as a bounded preference, centered on 1700 and saturating at 1100 and 2300. Familiar opening targets can range from 0.78 to 1.46 times their reference. The long target on consequential decisions varies by up to 14% in either direction. A lower setting also trims the extra clock allowance. Ordinary middlegame targets and direct recaptures have no blanket rating multiplier. These are engineering choices informed by the measurements.
- **Limits.** Real engine search and gesture delivery can exceed a short target. Unavailable clocks disable extensions. Slow classical games can exceed the app’s two-minute maximum by a large margin. The positional proxies cannot determine what a person knows or sees. There is no claim of matching an individual player or GM.

## Practice timing checks

These are planned seconds at the default five-second Natural setting, reference rating 1700 and a five-second emergency threshold. The test draws 100,000 samples for each clock and decision type. The material-offer example assumes a substantial local material loss on move 20 with 21 pieces and no previous expensive turn. Real positions vary. The critical columns describe that particular example, not every engine recommendation.

| Clock | Left | Familiar opening median | Simple recapture median | Normal median | Critical median | Critical P95 | Critical P99 |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1+0 | 45 | 0.37 | 0.53 | 0.88 | 2.15 | 2.72 | 3.00 |
| 3+2 | 120 | 1.01 | 0.90 | 3.75 | 10.23 | 15.76 | 17.40 |
| 3+2 | 18 | 0.41 | 0.45 | 0.74 | 0.90 | 1.10 | 1.15 |
| 3+2 | 12 | 0.05 | 0.21 | 0.34 | 0.38 | 0.47 | 0.49 |
| 10+0 | 120 | 1.01 | 0.90 | 2.68 | 5.74 | 7.05 | 7.38 |
| 10+0 | 500 | 1.01 | 0.90 | 7.83 | 18.31 | 59.32 | 74.12 |
| 15+10 | 700 | 1.01 | 0.90 | 10.82 | 25.23 | 68.54 | 96.61 |

The longer-pause draw and a minute-long deadline are different events. In the 10+0 example with 500 seconds remaining, 4.86% of the material-offer targets reached a minute. With 120 seconds left, none did. Shorter waits become zero when search has already used the target time. The calculation excludes time spent physically delivering a move.

The Stockfish 18 depth-seven tournament run at seed 1729 completed 1,200 simulated games and 67,981 automated moves with no clock expirations. Six starting clocks, five rating settings, several think-time settings, handoffs, increments and clock pressure were exercised. This is a regression check using simulated clocks. It cannot establish the timeout rate on a device.

## Reproduction and data notes

[Download the interactive explorer](timing/explorer.html) and open it in a browser to compare groups offline. The [aggregated observations](timing/observed.csv) are also available as CSV. The CSV stores game counts for a whole time control on every row. Do not sum those repeated counts. Use the moves column for group sizes. The all, rating and family summaries overlap. The online rating groups are disjoint within each decision category. Family rows cover opening moves. Family rows with a group suffix restrict the observations to that group.

From the repository root, run the following with Python 3, curl, zstd and a fresh directory with about four GB free. The first command downloads about 500 MB. The report retains aggregate counts and integer-second nearest-rank percentiles. Raw PGNs remain in the temporary directory.

```sh
study=$(mktemp -d)
python3 scripts/collect-clock-samples.py "$study"
python3 scripts/study-clocks.py --year-check "$study/2024.txt" "$study"/online-*.pgn > "$study/online.txt"
python3 scripts/study-clocks.py --gm "$study"/gm-*.pgn > "$study/gm.txt"
c++ -O2 -std=c++17 scripts/measure-practice-time.cpp -o "$study/measure"
"$study/measure"
tests/autoplay/run.sh --engine
tests/autoplay/run.sh --engine 1200 7 1729 tournament
```

- **Online.** [Monthly Lichess standard game exports](https://database.lichess.org/) (CC0). Each month from January 2022 to December 2024 contributes a 12 MiB byte range. The offsets cycle through 36 fractions of the file using a step of 17. Start decoding at the first full Zstandard frame in each slice. The [manifest](timing/slices.txt) lists the month, byte offset, frame offset and SHA-256. Select complete rated games with standard starts and a normal or time-forfeit result. Exclude marked bots. Report a player's own rating for that side only. Title-tagged online moves contribute to the overall group separately from the five untitled rating bands.
- **GM.** [Lichess broadcast archives](https://database.lichess.org/#broadcasts) from December 2024, August 2025 and December 2025, provided by Lichess under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The GM summary tables are adaptations under the same license. Include only explicitly tagged GM sides with recognized single-stage time controls. A game with two GMs contributes one game and both sides' decisions. Broadcast boards and clock feeds can be incomplete.
- **Accounting.** Keep complete single-line records with one clock per move. Compute previous same-side clock plus increment minus the new clock. Skip each player's first move, invalid deltas and moves starting below half the initial time. Whole-second timestamps can round a quick move to zero. Games are counted once per source record passing the game filters. The number of decisions depends on the move filters. Multiple moves by one player or in one game are correlated.
- **Categories.** Moves 2–6 are the opening. The London setup subset counts White's Bf4, e3, c3, Nf3, Nbd2 and Bd3 when the game is tagged London System. Other families use the ECO bands in the script. Consecutive captures on the same square count as recaptures on moves 11–30. Other middlegame includes every other move in that interval. Both samples are convenience samples. A group with few examples, especially 15+15 online, merits caution.
- **Regeneration.** Run `node scripts/opening-timing.cjs path/to/chess-openings > AutoPlay/OpeningKeys.inc` with the catalogue revision linked above. This uses the bundled chess.js library. The practice app never downloads games or ratings for this timing logic.
