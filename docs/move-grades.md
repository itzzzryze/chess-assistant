# How the assistant grades a move

**Analysis → Review rating** sets the playing strength used for future grades on both sides. Set it near your rating even if the practice engine plays at a different level. The Auto setting uses the configured engine rating. The assistant never reads an account rating. Only your moves count toward the accuracy panel.

## Expected points

The [Chess.com move classification article](https://support.chess.com/en/articles/8572705-how-are-moves-classified-what-is-a-blunder-or-brilliant-etc) describes the bands below. The local model estimates the expected result of a game, where a win scores 1, a draw 0.5 and a loss 0. The loss is the difference between the best continuation and the played move from the mover's perspective, floored at zero.

| Expected points lost | Regular grade |
| --- | --- |
| 0 | Best |
| Over 0 through 0.02 | Excellent |
| Over 0.02 through 0.05 | Good |
| Over 0.05 through 0.10 | Inaccuracy |
| Over 0.10 through 0.20 | Mistake |
| Over 0.20 | Blunder |

A change from 0.61 to 0.54 costs 0.07 and gets Inaccuracy. A large change in engine evaluation can cost very little if the position is still winning. Chess.com does not publish the exact rating conversion or all tie-breaking rules. This implementation assigns shared endpoints to the less severe grade.

A separate full-strength Stockfish 18 search compares up to three lines at the same completed depth. A cached move can be graded immediately. A move outside those lines needs the reply search. A cached loss over 0.10 also needs confirmation, and the less severe estimate wins. For a severe loss, both searches must reach depth six. A missing baseline or interrupted search can leave the move ungraded.

## Special cases

- **Forced** applies to an only legal move. An immediate mate otherwise gets Best.
- **Book** recognizes a known resulting position within ten moves, including transpositions and captures. The review index uses the repertoire and shared positions from the [Lichess opening collection](https://github.com/lichess-org/chess-openings/tree/48a8c0e733facfdc9a3723fe882e51ec28014074). Rebuild it with `node scripts/review-openings.cjs /path/to/chess-openings > AutoPlay/ReviewPositions.inc`. The timing system keeps its own familiarity rules.
- **Brilliant** requires a legal way to accept a meaningful piece sacrifice, a best or near-best result, a playable position afterward and no overwhelming win without it. A routine recapture or promotion is excluded.
- **Great** requires the clear first choice to save a likely loss or secure a win that the next move would give up. Routine recaptures and promotions are excluded. Both Great and Brilliant require stable comparative scores at depth eight or deeper. Lower ratings allow more leeway.
- **Miss** requires a preceding error that created a winning chance, followed by a move that gives it away. Missing the preceding grade suppresses this label.

These rules approximate the public definitions. Short engine searches, opening coverage and the difference between rating pools all affect the result.

## Rating calibration

We sampled the beginnings of monthly [Lichess standard game archives](https://database.lichess.org/) for 2022–2024. Of the 64,735 qualifying games, 42,583 were used for fitting and 22,152 from 2024 were held out. We kept normal endings, base times of at least one minute and opponents within 150 points. Within numeric evaluations 16 through 60 of each game, we used scores within six pawns. Every game has equal weight.

The fitted expected score is `1 / (1 + exp(-k * pawns))`. The app interpolates the rounded slopes between ratings 1000, 1400, 1800, 2150 and 2400 and clamps outside that range. The table compares held-out mean squared error against the previous fixed slope of 0.368208, using each band's rounded slope before interpolation. Lower is better.

| Average rating | Train | Held out | k | Previous | Fitted |
| --- | ---: | ---: | ---: | ---: | ---: |
| Below 1200 | 6,693 | 3,525 | 0.23 | 0.20019 | 0.19849 |
| 1200–1599 | 14,349 | 7,190 | 0.27 | 0.19828 | 0.19818 |
| 1600–1999 | 14,073 | 7,510 | 0.31 | 0.19266 | 0.19328 |
| 2000–2299 | 5,200 | 2,813 | 0.37 | 0.18101 | 0.18096 |
| 2300 and above | 2,268 | 1,114 | 0.41 | 0.18297 | 0.18208 |

The improvement is modest, and error increased slightly in the 1600–1999 band. The sample is restricted to annotated games. These measurements assess game result estimates and cannot establish agreement with Chess.com labels.

Run `python3 scripts/fit-review.py /path/to/samples` on uncompressed Lichess exports named YYYY-MM*.pgn with one movetext line per game. The sample above uses the first 12 MiB of each monthly compressed archive, keeping readable PGN records.
