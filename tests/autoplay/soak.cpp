#include "../../StockfishBridge.h"
#include "../../AutoPlay/Clock.h"
#include "../../AutoPlay/Position.h"
#include "../../AutoPlaySequence.h"

#include <algorithm>
#include <array>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <random>
#include <map>

// Exercise the production search and pacing together in seeded, local games.
// Simulated clocks let a full tournament run without UI automation or a server.
#define CHECK(condition) do { if (!(condition)) { std::fprintf(stderr, "%s:%d: %s\n", __FILE__, __LINE__, #condition); std::abort(); } } while (0)
using namespace autoplay;

struct Stats {
    int moves = 0, forced = 0, pressure = 0, flags = 0, manual = 0, lateSearch = 0;
    int byKind[5]{};
    int flaggedAfterWait = 0, handoffs = 0, pressureSaves = 0;
    double seconds[5]{};
};

int main(int argc, char **argv) {
    const int games = argc > 1 ? std::atoi(argv[1]) : 6;
    const int depth = argc > 2 ? std::atoi(argv[2]) : 6;
    const int seed = argc > 3 ? std::atoi(argv[3]) : 123;
    const bool match = argc > 4 && std::string(argv[4]) == "match";
    constexpr int starts[] = {30, 60, 180, 300, 600, 1800};
    std::mt19937 rng(seed);
    auto draw = [&] { return double(rng()) / rng.max(); };
    std::array<Stats, 6> stats{};
    const auto start = std::chrono::steady_clock::now();
    for (int id = 0; id < games; ++id) {
        const int timeControl = id % 6;
        const double initial = starts[timeControl];
        const int increment = (id / 6) % 2 == 0 ? 0 : (initial > 180 ? 5 : 1);
        auto &s = stats[timeControl];
        const int me = (id / 12 + id) % 2;
        const int opening = (id / 6) % 3 == 0 ? 5 : (id / 6) % 3 == 1 ? 0 : 10;
        Timing timing{Pace::Natural, (id / 6) % 2 == 0 ? 5. : 17., 0};
        std::string fen(Initial);
        Game game;
        std::map<std::string,int> repeats;
        double clock = initial;
        bool handedOver = false;
        for (int ply = 0; ply < 160; ++ply) {
            Board b;
            CHECK(readBoard(fen, b));
            CHECK(game.observe(b, me));
            CHECK(!game.observe(b, me));
            CHECK(game.completed == (ply + (me == 0)) / 2);
            CHECK(game.ourTurn() == (ply % 2 == me));
            auto position = fen.substr(0, fen.rfind(' ', fen.rfind(' ')-1));
            if (b.halfmoves >= 100 || b.pieces <= 2 || ++repeats[position] == 3) break;
            if (b.pieces == 3 && position.substr(0, position.find(' ')).find_first_of("NnBb") != std::string::npos) break;
            char moves[256 * 6]{};
            int n = chess::legalMoves(fen.c_str(), moves, 256);
            if (!n) break;
            Decision d;
            d.pieces = b.pieces;
            d.moveNumber = b.moveNumber;
            std::string choice, after;
            if (game.ourTurn() && !game.manualOpening(opening)) {
                CHECK(ply / 2 >= opening);
                if (!handedOver) {
                    CHECK(ply / 2 == opening);
                    handedOver = true;
                    ++s.handoffs;
                }
                auto begin = std::chrono::steady_clock::now();
                int limit = searchLimitMs(clock, d);
                auto result = chess::search(chess::currentTicket(), fen, depth, 3500, 3, limit);
                double latency = std::chrono::duration<double>(std::chrono::steady_clock::now()-begin).count();
                CHECK(result.count >= 1 && result.count <= std::min(n, 3));
                choice = result.lines[0].move;
                CHECK(chess::inspectMove(fen.c_str(), choice.c_str(), d, after));
                CHECK(d.legal == n && d.pieces == b.pieces);
                if (result.count > 1 && !result.lines[0].isMate)
                    d.ambiguity = stockfishAmbiguity(result.lines[0].score, result.lines[1].score);
                d.changes = result.lines[0].changes;
                d.recapture = d.capture && square(choice[2], choice[3]) == game.lastCapture;
                auto level = difficulty(d);
                double u = draw(), v = draw();
                double raw = thinkTime(timing, level, u, v);
                Deadline deadline;
                deadline.plan(0, latency, timing, level, u, v);
                double before = clock;
                deadline.constrain(0, latency, std::max(0., clock - latency), d, level);
                double wait = deadline.wait(latency);
                CHECK(wait >= 0 && wait <= raw && wait <= MaxThink);
                if (clock - latency <= 5) { CHECK(wait == 0); ++s.pressure; }
                double delivery = gestureTiming(std::max(0., clock - latency - wait)).delivery(Input::Automatic);
                clock -= wait + latency + delivery;
                ++s.moves;
                if (level == Difficulty::Forced) ++s.forced;
                if (latency > limit / 1000. + .1) ++s.lateSearch;
                if (clock <= 0) {
                    ++s.flags;
                    if (wait > 0) ++s.flaggedAfterWait;
                    break;
                }
                if (before - latency <= 5 && raw > before) ++s.pressureSaves;
                s.byKind[int(level)]++;
                s.seconds[int(level)] += before - clock;
                clock += increment;
            } else {
                if (game.ourTurn()) {
                    CHECK(ply / 2 < opening);
                    ++s.manual;
                    clock = std::max(0.5, clock - std::min(0.025 * initial, 1 + draw() * 5) + increment);
                }
                // Vary the opening and opponent replies instead of walking one PV.
                if ((!match && (ply < 10 || draw() < .18)) || (match && ply < 2)) choice = moves + 6 * (rng() % n);
                else {
                    auto result = chess::search(chess::currentTicket(), fen, match ? std::min(depth, 11) : std::min(depth, 7), 3500, 3, 250);
                    CHECK(result.count);
                    choice = result.lines[draw() < (match && ply > 12 ? .97 : .7) ? 0 : rng() % result.count].move;
                }
                CHECK(chess::inspectMove(fen.c_str(), choice.c_str(), d, after));
            }
            const auto placement = after.substr(0, after.find(' '));
            CHECK(chess::nextPosition(fen.c_str(), placement.c_str()) == after);
            fen = after;
        }
        if ((id+1) % 12 == 0) {
            std::printf("completed=%d/%d depth=%d elapsed=%.1fs\n", id+1, games, depth,
                std::chrono::duration<double>(std::chrono::steady_clock::now()-start).count());
            std::fflush(stdout);
        }
    }
    for (int i = 0; i < 6; ++i) {
        auto &s = stats[i];
        std::printf("%4ds moves=%d manual=%d forced=%d low=%d flags=%d slow=%d average seconds by level",
            starts[i], s.moves, s.manual, s.forced, s.pressure, s.flags, s.lateSearch);
        for (int k = 0; k < 5; ++k)
            std::printf(" %.2f(%d)", s.seconds[k]/std::max(1,s.byKind[k]), s.byKind[k]);
        std::printf(" handoffs=%d pressure_saves=%d flagged_with_wait=%d\n", s.handoffs, s.pressureSaves, s.flaggedAfterWait);
        CHECK(!s.flaggedAfterWait);
    }
}
