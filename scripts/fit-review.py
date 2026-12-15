"""Fit review curves from YYYY-MM*.pgn Lichess standard game samples."""
import argparse
import math
import re
from collections import defaultdict
from pathlib import Path

BANDS = (0, 1200, 1600, 2000, 2300)
RESULTS = {b"1-0": 1, b"0-1": 0, b"1/2-1/2": 0.5}
EVALUATION = re.compile(rb"\[%eval (-?\d+(?:\.\d+)?)\]")
HEADER = re.compile(rb'^\[(WhiteElo|BlackElo|Result|TimeControl|Termination) "([^"]+)"\]')


def games(path):
    # Lichess exports the full movetext on one line, with White-relative scores.
    headers = {}
    with path.open("rb") as source:
        for line in source:
            if line.startswith(b"[Event "):
                headers.clear()
            match = HEADER.match(line)
            if match:
                headers[match[1]] = match[2]
            if not line.startswith(b"1. ") or b"%eval" not in line or headers.get(b"Termination") != b"Normal":
                continue
            try:
                white, black = int(headers[b"WhiteElo"]), int(headers[b"BlackElo"])
                result = RESULTS[headers[b"Result"]]
                seconds = int(headers[b"TimeControl"].split(b"+")[0])
            except (KeyError, ValueError):
                continue
            if abs(white - black) > 150 or seconds < 60:
                continue
            values = map(float, EVALUATION.findall(line)[15:60])
            sample = [x for x in values if abs(x) <= 6]
            if sample:
                band = max(b for b in BANDS if b <= (white + black) / 2)
                yield band, (sample, result)


def expected(x, slope):
    return 1 / (1 + math.exp(-slope * x))


def fit(train):
    # Bisect the log-likelihood derivative, giving each game equal weight.
    low, high = 0, 1.5
    for _ in range(18):
        mid = (low + high) / 2
        derivative = sum(sum(x * (y - expected(x, mid)) for x in xs) / len(xs) for xs, y in train)
        if derivative > 0:
            low = mid
        else:
            high = mid
    return mid


def mse(test, slope):
    return sum(sum((y - expected(x, slope)) ** 2 for x in xs) / len(xs) for xs, y in test) / len(test)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    train, test = defaultdict(list), defaultdict(list)
    for path in sorted(args.directory.glob("*.pgn")):
        if not path.name.startswith(("2022-", "2023-", "2024-")):
            continue
        target = test if path.name.startswith("2024-") else train
        for band, game in games(path):
            target[band].append(game)
    print("band train test slope old_mse new_mse")
    for band in BANDS:
        if not train[band] or not test[band]:
            parser.error(f"need training and held-out games for band {band}")
        slope = fit(train[band])
        print(band, len(train[band]), len(test[band]), f"{slope:.5f}",
              f"{mse(test[band], .368208):.5f}", f"{mse(test[band], round(slope, 2)):.5f}", flush=True)


if __name__ == "__main__":
    main()
