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
