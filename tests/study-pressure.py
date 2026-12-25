"""Small synthetic PGNs for scripts/study-pressure.py. No network access."""
import csv
import io
from pathlib import Path
import runpy
import unittest

study = runpy.run_path(str(Path(__file__).resolve().parents[1] / "scripts/study-pressure.py"))
survey = study["Survey"]
control = study["control"]


def fixture(moves, **tags):
    fields = dict(Event="Rated Blitz game", Site="https://lichess.org/example1", TimeControl="180+2",
                  Result="1-0", Termination="Normal")
    fields.update(tags)
    return "".join(f'[{key} "{value}"]\n' for key, value in fields.items()) + "\n" + moves + " 1-0\n"


moves = ("1. e4 { [%clk 0:03:00] } 1... e5 { [%clk 0:03:00] } "
         "2. Nf3 { [%clk 0:00:18] } 2... Nc6 { [%clk 0:02:59] } "
         "3. Bb5 { [%eval 0.1] [%clk 0:00:19] } 3... a6 { [%clk 0:02:59] }")


class Pressure(unittest.TestCase):
    def test_controls(self):
        for tc in ("3+2", "3 min. + 2 s. per move", "3'+2", "180+2"):
            self.assertEqual(control(tc, True), "180+2")
        self.assertIsNone(control("3+2", False))
        self.assertIsNone(control("90+30", True))
        self.assertIsNone(control("180+2 then 60", True))

    def test_clock_and_dedup(self):
        report = survey()
        game = fixture(moves, WhiteTitle="GM")
        report.consume("online-2025-01.zst", io.StringIO(game + game))
        out = io.StringIO()
        report.report(out)
        rows = list(csv.DictReader(io.StringIO(out.getvalue())))
        selected = [r for r in rows if r["source"] == "online" and r["group"] == "all"]
        self.assertEqual(sum(int(r["moves"]) for r in selected), 4)
        self.assertEqual(report.games["online", "180+2"], 1)
        self.assertEqual(sum(int(r["moves"]) for r in rows if r["source"] == "online-GM"), 2)
        low, = [r for r in selected if r["seconds_left"] == "16-20"]
        self.assertEqual(low["p50_s"], "1")  # 18 + 2 - 19, using White's own clock
        self.assertEqual(low["at_most_1s_pct"], "100.00")

    def test_gm_side(self):
        report = survey()
        game = fixture(moves, BlackTitle="GM", GameURL="https://lichess.org/broadcast/event/one")
        report.consume("gm-2023-12.zst", io.StringIO(game + fixture(moves)))
        self.assertEqual(len(report.seen), 1)
        self.assertEqual(report.counts["broadcast-GM", "180+2", "all", 10], {3: 1, 2: 1})

    def test_paired(self):
        report = survey()
        # Each player needs two usable moves in *each* window of the same game.
        turns = [(21, 89, 4, False, False, 0), (23, 71, 8, False, False, 0),
                 (36, 20, 1, False, False, 1), (39, 18, 3, False, False, 1)]
        report.compare("online", "180+0", "check", turns)
        self.assertFalse(report.pairs)
        report.compare("online", "180+0", "check", [(*m[:-1], 0) for m in turns] +
                       [(19, 85, 25, False, False, 0), (40, 17, 15, True, False, 0)])
        out = io.StringIO()
        report.paired_report(out)
        self.assertIn("online,180+0,check,61-90,1,2.000,6.000,-4.000,100.00", out.getvalue())

    def test_rejects(self):
        for text in (fixture(moves, WhiteTitle="BOT"), fixture(moves, Termination="Abandoned"),
                     fixture(moves, FEN="unknown"), fixture(moves, Result="*"),
                     fixture(moves.replace("0:03:00", "0:01:30")), fixture(moves)[:-1],
                     fixture(moves.replace(" { [%clk 0:00:18] }", ""))):
            report = survey()
            report.consume("online-2025-01.zst", io.StringIO(text))
            self.assertFalse(report.seen)


if __name__ == "__main__":
    unittest.main()
