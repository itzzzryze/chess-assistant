"""Replay London sidelines from the five later months of the clock study."""
import argparse
from collections import Counter
from pathlib import Path
import random
import runpy
import sys

import chess

study = runpy.run_path(str(Path(__file__).with_name("study-pressure.py")))


def london_lines(lines):
    tags = {}
    for line in lines:
        if line.startswith("[Event "):
            tags.clear()
        match = study["HEADER"].match(line)
        if match:
            tags[match[1]] = match[2]
        if not line.startswith("1. "):
            continue
        opening = tags.get("Opening", "")
        if ("London System" not in opening or "Jobava" in opening or "FEN" in tags
                or tags.get("TimeControl") not in study["CONTROLS"]
                or tags.get("Termination") not in ("Normal", "Time forfeit")
                or not tags.get("Event", "").startswith("Rated ")
                or "BOT" in (tags.get("BlackTitle"), tags.get("WhiteTitle"))):
            continue
        # A separate annotation can occur between the SAN and its clock.
        plies = study["PLY"].findall(study["EXTRA"].sub("", line))
        if len(plies) >= 6:
            yield [entry[0].rstrip("!?") for entry in plies[:20]]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cache", type=Path)
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    positions = {}
    counts = Counter()
    games = 0
    for entry in study["MANIFEST"].read_text().splitlines():
        if not entry.startswith("online-") or entry < "online-2026-07":
            continue
        for line in london_lines(study["decoded"](args.cache, entry)):
            games += 1
            board = chess.Board()
            for ply, san in enumerate(line):
                if ply >= 2 and board.turn == chess.WHITE:
                    fen = board.fen()
                    key = " ".join(fen.split()[:4])
                    positions.setdefault(key, fen)
                    counts[key] += 1
                board.push_san(san)
    keys = list(positions)
    random.Random(217).shuffle(keys)
    print(games, "games,", len(keys), "positions,", sum(counts.values()), "visits", file=sys.stderr)
    for key in keys:
        print(counts[key], positions[key])


if __name__ == "__main__":
    main()
