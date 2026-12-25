"""Reproduce the blitz/bullet study. Store only compressed source slices and aggregate counts."""
import argparse
from bisect import bisect_left
from collections import Counter, defaultdict
import csv
from hashlib import sha256
from pathlib import Path
import re
import statistics
import subprocess
import sys
import tempfile

MANIFEST = Path(__file__).resolve().parents[1] / "docs/timing/pressure-slices.txt"
CONTROLS = {"60+0", "60+1", "120+1", "180+0", "180+2", "300+0", "300+3"}
LIMITS = [5, 10, 15, 20, 30, 45, 60, 90, 120, 150, 190, 240, 300]
BANDS = [f"{lo + 1}-{hi}" for lo, hi in zip([0] + LIMITS, LIMITS)] + ["301+"]
HEADER = re.compile(r'^\[(\w+) "([^"]*)"\]$')
PLY = re.compile(r'(\S+) \{[^{}]*?\[%clk (\d+):([0-5]\d):([0-5]\d)\][^{}]*\}')
EXTRA = re.compile(r'\{(?![^{}]*\[%clk )[^{}]*\}\s*')
SKIP = re.compile(r'\{[^{}]*\}|\d+\.+')
CAPTURE = re.compile(r'x([a-h][1-8])')
DURATION = re.compile(
    r"(\d+)\s*(?:min(?:ute)?s?\.?|')?\s*\+\s*(\d+)"
    r"(?:\s*s(?:ec(?:ond)?s?)?\.?(?:\s+increment)?(?:\s+per move)?"
    r"(?:,? starting (?:from|with) move (?:1|one))?)?", re.I)


def decoded(root, row):
    name, start, size, offset, digest = row.split()
    broadcast = name.startswith("gm-")
    month = name.split("-", 1)[1].removesuffix(".zst")
    path = root / name
    if not path.exists():
        kind = "broadcast/lichess_db_broadcast_" if broadcast else "standard/lichess_db_standard_rated_"
        url = f"https://database.lichess.org/{kind}{month}.pgn.zst"
        span = [] if broadcast else ["--range", f"{start}-{int(start) + int(size) - 1}"]
        with tempfile.TemporaryDirectory(dir=root) as work:
            temp = Path(work) / name
            subprocess.run(["curl", "-fsSL", "--retry", "2", "--max-filesize", size, *span,
                            "--output", str(temp), url], check=True)
            if sha256(temp.read_bytes()).hexdigest() != digest:
                raise ValueError(f"{name} download changed")
            temp.replace(path)
    if sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"{name} hash mismatch")
    with path.open("rb") as src:
        src.seek(int(offset))
        with subprocess.Popen(["zstd", "-dc"], stdin=src, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, encoding="utf-8", errors="replace") as proc:
            yield from proc.stdout
            error = proc.stderr.read()
            # Ranges typically end partway through the final frame.
            if proc.wait() and (broadcast or "premature" not in error):
                raise ValueError(error)


def control(text, broadcast):
    if broadcast:
        duration = DURATION.fullmatch(text)
        if not duration:
            return None
        base, inc = map(int, duration.groups())
        if base < 10:
            base *= 60
        text = f"{base}+{inc}"
    return text if text in CONTROLS else None


def records(lines, broadcast):
    tags = {}
    for line in lines:
        if line.startswith("["):
            match = HEADER.match(line)
            if match:
                if match[1] == "Event":
                    tags = {}
                tags[match[1]] = match[2]
            continue
        if not line.startswith("1. ") or "Event" not in tags or not line.endswith("\n"):
            continue
        tc = control(tags.get("TimeControl", ""), broadcast)
        result = tags.get("Result")
        if not tc or result not in ("1-0", "0-1", "1/2-1/2") or not line.rstrip().endswith(" " + result):
            continue
        if "FEN" in tags or tags.get("Variant", "Standard") != "Standard":
            continue
        titles = [tags.get(side + "Title") for side in ("White", "Black")]
        if "BOT" in titles or (broadcast and "GM" not in titles):
            continue
        if not broadcast and (not tags["Event"].startswith("Rated ") or
                              tags.get("Termination") not in ("Normal", "Time forfeit")):
            continue
        url = tags.get("GameURL" if broadcast else "Site", "")
        if not url.startswith("https://lichess.org/"):
            continue
        if line.count("{") != line.count("[%clk "):
            line = EXTRA.sub("", line)
        plies = PLY.findall(line)
        if (len(plies) < 4 or len(plies) != line.count("[%clk ") or
                len(SKIP.sub("", line).split()) != len(plies) + 1):
            continue
        base, inc = map(int, tc.split("+"))
        clocks = [base, base]
        moves = []
        last = None
        for i, (san, h, m, s) in enumerate(plies):
            side = i % 2
            previous = clocks[side]
            clocks[side] = int(h) * 3600 + int(m) * 60 + int(s)
            hit = CAPTURE.search(san)
            reply = bool(hit and last and hit[1] == last[1])
            last = hit
            if i < 2:
                # A half-time (berserk) clock is a different time control.
                if not 0.8 * base <= clocks[side] <= base + inc + 1:
                    break
                continue
            elapsed = previous + inc - clocks[side]
            if (previous <= 0 or elapsed < 0 or elapsed > previous or
                    previous > base + (i // 2) * inc + 1):
                continue
            if broadcast and titles[side] != "GM":
                continue
            moves.append((i // 2 + 1, previous, elapsed, reply, titles[side] == "GM", side))
        else:
            if moves:
                yield url, tc, moves


class Survey:
    def __init__(self):
        self.seen = set()
        self.games = Counter()
        self.counts = defaultdict(Counter)
        self.pairs = defaultdict(list)

    def compare(self, source, tc, split, moves):
        # Equal weight per side, within one game. Require multiple samples
        # in both windows so a single long think cannot define either mean.
        upper = (31, 45) if tc.startswith("60+") else (61, 90)
        times = [[[], []], [[], []]]
        for n, before, spent, reply, _, side in moves:
            if not 21 <= n <= 40 or reply:
                continue
            if 16 <= before <= 20:
                times[side][0].append(spent)
            elif upper[0] <= before <= upper[1]:
                times[side][1].append(spent)
        for short, normal in times:
            if min(len(short), len(normal)) >= 2:
                self.pairs[source, tc, split, upper].append((sum(short)/len(short), sum(normal)/len(normal)))

    def consume(self, name, lines):
        broadcast = name.startswith("gm-")
        source = "broadcast-GM" if broadcast else "online"
        split = "broadcast" if broadcast else "check" if name >= "online-2026-07" else "fit"
        for url, tc, moves in records(lines, broadcast):
            if url in self.seen:
                continue
            self.seen.add(url)
            self.games[source, tc] += 1
            if not broadcast and any(move[4] for move in moves):
                self.games["online-GM", tc] += 1
            self.compare(source, tc, split, moves)
            for n, before, spent, reply, gm, _ in moves:
                band = bisect_left(LIMITS, before)
                self.counts[source, tc, "all", band][spent] += 1
                if gm and not broadcast:
                    self.counts["online-GM", tc, "all", band][spent] += 1
                if n <= 10:
                    self.counts[source, tc, "opening", band][spent] += 1
                elif reply:
                    self.counts[source, tc, "recapture", band][spent] += 1
                else:
                    self.counts[source, tc, "other", band][spent] += 1
                    if 21 <= n <= 40 and not broadcast:
                        self.counts[source, tc, "21-40-" + split, band][spent] += 1

    def report(self, stream):
        out = csv.writer(stream, lineterminator="\n")
        out.writerow(["source", "control", "games_in_control", "group", "seconds_left", "moves",
                      "mean_s", "p50_s", "p90_s", "p95_s", "at_most_1s_pct"])
        for (src, tc, group, band), counts in sorted(self.counts.items()):
            total = sum(counts.values())
            avg = sum(t * c for t, c in counts.items()) / total
            out.writerow([src, tc, self.games[src, tc], group, BANDS[band], total, f"{avg:.3f}",
                          *(quantile(counts, pct) for pct in (50, 90, 95)),
                          f"{100 * (counts[0] + counts[1]) / total:.2f}"])

    def paired_report(self, stream):
        out = csv.writer(stream, lineterminator="\n")
        out.writerow(["source", "control", "split", "other_seconds_left", "paired_sides",
                      "mean_16_20_s", "mean_other_s", "median_change_s", "faster_pct"])
        for (src, tc, split, (lo, hi)), pairs in sorted(self.pairs.items()):
            n = len(pairs)
            out.writerow([src, tc, split, f"{lo}-{hi}", n,
                          f"{statistics.mean(a for a, _ in pairs):.3f}",
                          f"{statistics.mean(b for _, b in pairs):.3f}",
                          f"{statistics.median(a - b for a, b in pairs):.3f}",
                          f"{100 * sum(a < b for a, b in pairs) / n:.2f}"])


def quantile(counts, pct):
    need = sum(counts.values()) * pct
    for seconds, count in sorted(counts.items()):
        need -= count * 100
        if need <= 0:
            return seconds


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cache", type=Path)
    parser.add_argument("--manifest", type=Path, default=MANIFEST)
    parser.add_argument("--pairs", type=Path, help="Optional same-game, same-side comparison CSV")
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    survey = Survey()
    for entry in args.manifest.read_text().splitlines():
        filename = entry.split()[0]
        survey.consume(filename, decoded(args.cache, entry))
        print(filename, len(survey.seen), file=sys.stderr, flush=True)
    survey.report(sys.stdout)
    if args.pairs:
        with args.pairs.open("w", newline="") as out:
            survey.paired_report(out)
