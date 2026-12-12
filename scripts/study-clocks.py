"""Aggregate Lichess PGN clock deltas. Reads complete, single-line movetext only."""
import argparse
import collections
import concurrent.futures
import math
import re
import sys

online = {"60+0", "120+1", "180+0", "180+2", "300+0", "300+3", "600+0", "600+5", "900+10", "900+15"}
broadcast = {(3, 2), (10, 5), (15, 10), (90, 30)}
header = re.compile(r'^\[(\w+) "([^"]*)"\]$')
ply = re.compile(r'(\S+) \{[^{}]*?\[%clk (\d+):(\d\d):(\d\d)\][^{}]*\}')
extra_comments = re.compile(r'\{(?![^{}]*\[%clk )[^{}]*\}\s*')
san_tokens = re.compile(r'\{[^{}]*\}|\d+\.+')
capture = re.compile(r'x([a-h][1-8])')
minutes = re.compile(r"(\d+)\s*(?:min(?:ute)?s?\.?|')?\s*\+\s*(\d+)(?:\s*s(?:ec(?:ond)?s?)?\.?(?:\s+(?:increment|per move))?)?")
london = {"Bf4", "e3", "c3", "Nf3", "Nbd2", "Bd3"}


def control(tc, otb):
    if not otb:
        return tc if tc in online else None
    match = minutes.fullmatch(tc.lower())
    if not match:
        return None
    base, inc = map(int, match.groups())
    if base >= 600 and base % 60 == 0:
        base //= 60
    return f"{base * 60}+{inc}" if (base, inc) in broadcast else None


def family(tags):
    name = tags.get("Opening", "")
    if "London System" in name:
        return "London"
    code = tags.get("ECO", "")
    for low, high, label in (
        ("B20", "B99", "Sicilian"), ("C00", "C19", "French"), ("B10", "B19", "Caro-Kann"),
        ("C50", "C59", "Italian"), ("C60", "C99", "Spanish"), ("B01", "B01", "Scandinavian"),
        ("D10", "D19", "Slav"), ("D06", "D69", "Queens-Gambit"), ("E60", "E99", "Kings-Indian"),
        ("A10", "A39", "English"), ("E20", "E59", "Nimzo-Indian"), ("C42", "C43", "Petrov"),
        ("B07", "B09", "Pirc"), ("C44", "C45", "Scotch"), ("D70", "D99", "Grunfeld")):
        if low <= code <= high:
            return label
    return "Other"


def cohort(tags, side, otb):
    title = tags.get(side + "Title")
    if otb:
        return "GM" if title == "GM" else None
    if title:
        return "titled"
    elo = tags.get(side + "Elo", "")
    if not elo.isdigit():
        return None
    return ("under1200", "1200-1599", "1600-1999", "2000-2299", "2300+")[sum(
        int(elo) >= threshold for threshold in (1200, 1600, 2000, 2300))]


def study(path, otb):
    groups = collections.defaultdict(collections.Counter)
    games = collections.Counter()
    tags = {}
    stream = sys.stdin if path == "-" else open(path, encoding="utf-8", errors="replace")
    for line in stream:
        if line.startswith("["):
            match = header.match(line)
            if match:
                if match[1] == "Event":
                    tags = {}
                tags[match[1]] = match[2]
            continue
        if not line.startswith("1. ") or "Event" not in tags:
            continue
        tc = control(tags.get("TimeControl", ""), otb)
        if not tc or "FEN" in tags or tags.get("Variant", "Standard") != "Standard":
            continue
        if not otb and (not tags["Event"].startswith("Rated ") or
                        tags.get("Termination") not in ("Normal", "Time forfeit")):
            continue
        if "BOT" in (tags.get("WhiteTitle"), tags.get("BlackTitle")):
            continue
        result = tags.get("Result")
        if result not in ("1-0", "0-1", "1/2-1/2") or not line.rstrip().endswith(" " + result):
            continue
        sides = [cohort(tags, s, otb) for s in ("White", "Black")]
        if not any(sides):
            continue
        if line.count("{") != line.count("[%clk "):
            line = extra_comments.sub("", line)
        moves = ply.findall(line)
        if len(moves) < 4 or len(moves) != line.count("[%clk "):
            continue
        if len(san_tokens.sub("", line).split()) != len(moves) + 1:
            continue
        base, inc = map(int, tc.split("+"))
        clocks = [base, base]
        opening = family(tags)
        last = None
        games[tc] += 1
        for i, (san, h, m, s) in enumerate(moves):
            n = i // 2 + 1
            if n > 30:
                break
            side = i % 2
            old = clocks[side]
            clocks[side] = int(h) * 3600 + int(m) * 60 + int(s)
            seconds = old + inc - clocks[side]
            hit = capture.search(san)
            reply = hit and last and hit[1] == last[1]
            last = hit
            if n == 1 or seconds < 0 or seconds > old or not sides[side] or old > base + (n + 1) * inc + 3:
                continue
            if old < .5 * base:
                continue
            if n <= 6:
                kind = "opening"
                groups[tc, "family", opening][seconds] += 1
                groups[tc, "family-" + sides[side], opening][seconds] += 1
                if side == 0 and opening == "London" and san in london:
                    groups[tc, "all", "setup"][seconds] += 1
            elif n >= 11:
                kind = "recapture" if reply else "other"
            else:
                continue
            groups[tc, sides[side], kind][seconds] += 1
            groups[tc, "all", kind][seconds] += 1
    return groups, games


def quantile(counts, fraction):
    need = math.ceil(sum(counts.values()) * fraction)
    for seconds, count in sorted(counts.items()):
        need -= count
        if need <= 0:
            return seconds


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gm", action="store_true", help="Broadcast PGNs, GM moves only")
    parser.add_argument("--year-check", help="Write separate summary of 2024 online games")
    parser.add_argument("paths", nargs="*", default=["-"])
    args = parser.parse_args()
    groups = collections.defaultdict(collections.Counter)
    games = collections.Counter()
    recent = collections.defaultdict(collections.Counter)
    recent_games = collections.Counter()
    if args.paths == ["-"]:
        groups, games = study("-", args.gm)
    else:
        with concurrent.futures.ProcessPoolExecutor(4) as pool:
            jobs = [pool.submit(study, path, args.gm) for path in args.paths]
            for path, job in zip(args.paths, jobs):
                data, numbers = job.result()
                games.update(numbers)
                for key, counts in data.items():
                    groups[key].update(counts)
                if args.year_check and "2024-" in path:
                    recent_games.update(numbers)
                    for key, counts in data.items():
                        recent[key].update(counts)

    def report(groups, games, stream):
        print("control games cohort group moves p50 p90 p95 p99 >=60s", file=stream)
        for (tc, bucket, group), counts in sorted(groups.items()):
            print(tc, games[tc], bucket, group, sum(counts.values()),
                  *(quantile(counts, p) for p in (.5, .9, .95, .99)),
                  sum(c for t, c in counts.items() if t >= 60), file=stream)

    report(groups, games, sys.stdout)
    if args.year_check:
        with open(args.year_check, "w") as stream:
            report(recent, recent_games, stream)
