"""Run with Playwright, Chromium and a Stockfish 18 executable on PATH (or STOCKFISH)."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

from playwright.sync_api import sync_playwright

REVIEW = Path(__file__).resolve().parents[1] / "review"
START = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
FOOLS_MATE = {"start": START, "moves": "f2f3 e7e5 g2g4 d8h4", "color": 0, "date": 0}


class ReviewTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.pw = sync_playwright().start()
        cls.browser = cls.pw.chromium.launch(executable_path=shutil.which("chromium"))
        engine = os.environ.get("STOCKFISH") or shutil.which("stockfish")
        if not engine:
            raise RuntimeError("Set STOCKFISH to the Stockfish 18 executable")
        cls.engine = subprocess.Popen([engine], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                      text=True, bufsize=1)
        cls.html = (REVIEW / "index.html").read_text().replace(
            "/* CHESS_LIBRARY */", (REVIEW / "vendor/chess.js").read_text()).replace(
            "/* REVIEW_SCRIPT */", (REVIEW / "review.js").read_text())

    @classmethod
    def tearDownClass(cls):
        cls.engine.communicate("quit\n", timeout=10)
        cls.browser.close()
        cls.pw.stop()

    def setUp(self):
        self.page = self.browser.new_page(viewport={"width": 390, "height": 844})
        self.errors = []
        self.page.on("pageerror", lambda exc: self.errors.append(str(exc)))
        self.requests = []

    def tearDown(self):
        self.page.close()
        self.assertEqual(self.errors, [])

    def score(self, fen):
        self.requests.append(fen)
        self.engine.stdin.write(f"position fen {fen}\ngo depth 12\n")
        self.engine.stdin.flush()
        result = {}
        for line in self.engine.stdout:
            match = re.search(r" score (cp|mate) (-?\d+) .*?pv (\w+)", line)
            if match:
                result = {"mate": match[1] == "mate", "score": int(match[2]), "move": match[3]}
            if line.startswith("bestmove"):
                return result
        raise RuntimeError("Engine stopped")

    def open(self, games, retry=False, evaluate=None):
        def message(req):
            return {"games": games, "retry": retry} if req["action"] == "open" else (evaluate or self.score)(req["fen"])
        self.page.expose_function("postReviewMessage", message)
        self.page.evaluate("window.webkit = {messageHandlers: {review: {postMessage: window.postReviewMessage}}}")
        self.page.set_content(self.html)

    def test_timeline_and_independent_retry_reply(self):
        self.open([FOOLS_MATE])
        page = self.page
        page.locator("#progress").filter(has_text="5 positions").wait_for()
        page.click("#drop")
        self.assertIn("2. g4", page.inner_text("#details"))
        page.click("#retryMove")
        page.get_by_role("heading", name="Retry 1 of 1").wait_for()
        page.click("#back")
        page.click("#drop")
        page.click("#next")
        self.assertIn("Checkmate", page.inner_text("#details"))
        page.click("#retry")
        self.assertEqual(page.inner_text("#details"), "White to move. Tap a piece, then its destination.")
        self.assertTrue(page.locator("#timeline").is_hidden())
        page.click('[data-square="e2"]')
        page.click('[data-square="e5"]')
        self.assertIn("illegal", page.inner_text("#details"))
        page.click('[data-square="e4"]')
        page.wait_for_selector("#reply")
        self.assertIn("You tried e4.", page.inner_text("#details"))
        self.assertTrue(self.requests[-1].startswith("rnbqkbnr/pppp1ppp/8/4p3/4P3/5P2/PPPP2PP/RNBQKBNR b"))
        page.click("#reply")
        page.click("#back")
        self.assertTrue(page.locator("#timeline").is_visible())

    def test_three_largest_personal_losses_in_order(self):
        # Fixed evaluations isolate ranking from differences between engine versions.
        moves = "a2a3 h7h6 b2b3 g7g6 c2c3 f7f6 d2d3 e7e6"
        record = {"start": START, "moves": moves, "color": 0, "date": 0}
        def score(fen):
            fields = fen.split()
            if fields[1] == "w":
                return {"move": "g1f3", "score": 0, "mate": False}
            return {"move": "b8c6", "score": [300, 600, 100, 150][int(fields[-1]) - 1], "mate": False}
        self.open([record], retry=True, evaluate=score)
        for i, original_square in enumerate(["b2", "a2", "d2"]):
            self.page.get_by_role("heading", name=f"Retry {i + 1} of 3").wait_for()
            self.assertIn("White pawn", self.page.locator(f'[data-square="{original_square}"]').get_attribute("aria-label"))
            self.page.click('[data-square="g1"]')
            self.page.click('[data-square="f3"]')
            self.page.click("#advance")
        self.page.get_by_role("heading", name="Game review timeline").wait_for()
        # The third retry was White's fourth move. Finishing returns to its starting position.
        self.assertIn("3… f6", self.page.inner_text("#details"))

    def test_promotion_choice_and_draw_after_retry(self):
        record = {"start": "7k/P7/8/8/8/8/8/7K w - - 0 1", "moves": "a7a8n", "color": 0, "date": 0}
        self.open([record], retry=True)
        page = self.page
        page.get_by_role("heading", name="Retry 1 of 1").wait_for()
        page.click('[data-square="a7"]')
        page.click('[data-square="a8"]')
        self.assertEqual(page.locator("#promotion button").count(), 4)
        page.get_by_role("button", name="Promote to knight").click()
        self.assertIn("Draw.", page.inner_text("#details"))
        self.assertTrue(page.locator("#reply").is_hidden())
        page.get_by_role("button", name="Finish retries").click()
        self.assertTrue(page.locator("#graph").is_visible())

    def test_castling_and_en_passant_from_custom_starts(self):
        castle = {"start": "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1",
                  "moves": "e1g1 e8c8", "color": 0, "date": 0}
        ep = {"start": "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 42", "moves": "e5d6", "color": 0, "date": 0}
        self.open([castle, ep])
        page = self.page
        page.locator("#progress").filter(has_text="3 positions").wait_for()
        page.click("#next")
        self.assertIn("1. O-O", page.inner_text("#details"))
        page.click("#next")
        self.assertIn("1… O-O-O", page.inner_text("#details"))
        page.select_option("#games", "1")
        page.locator("#progress").filter(has_text="2 positions").wait_for()
        page.click("#next")
        self.assertIn("42. exd6", page.inner_text("#details"))
        self.assertEqual(page.locator('[data-square="d5"]').get_attribute("aria-label"), "d5 empty")

    def test_empty_and_offline(self):
        self.open([])
        self.page.get_by_text("Play a game", exact=False).wait_for()
        self.assertTrue(self.page.locator("main").is_hidden())
        self.assertEqual(self.requests, [])

    def test_bot_reconstruction_and_gap(self):
        after_e4 = "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1"
        gap = "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 1"
        self.open([{"positions": [START, after_e4, gap], "date": 0, "color": 1}])
        self.page.locator("#progress").filter(has_text="3 positions").wait_for()
        self.assertIn("Partial", self.page.inner_text("#note"))
        self.assertEqual(self.page.locator(".square").first.get_attribute("data-square"), "h1")
        self.page.click("#next")
        self.assertIn("1. e4", self.page.inner_text("#details"))
        self.page.click("#next")
        self.assertIn("Capture resumed", self.page.inner_text("#details"))
        self.assertTrue(self.page.locator("#retry").is_disabled())

    def test_switch_game_unknown_side_and_direct_retry(self):
        unknown = dict(FOOLS_MATE, color=-1)
        self.open([unknown, dict(FOOLS_MATE, color=1)], retry=True)
        page = self.page
        page.locator("#progress").filter(has_text="5 positions").wait_for()
        self.assertTrue(page.locator("#retry").is_disabled())
        page.select_option("#color", "w")
        page.get_by_role("heading", name=re.compile("Retry 1")).wait_for()
        page.select_option("#games", "1")
        page.locator("#progress").filter(has_text="5 positions").wait_for()
        self.assertEqual(page.locator(".square").first.get_attribute("data-square"), "h1")
        self.assertTrue(page.locator("#retry").is_disabled())


if __name__ == "__main__":
    unittest.main()
