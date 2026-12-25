// Feed the production opening selector legal positions from sample-london.py.
#include "../../AutoPlay/OpeningPlan.h"
#include "../../StockfishBridge.h"
#include <iostream>

namespace {
struct Counts {
    size_t positions = 0, visits = 0;
    void add(size_t n) { ++positions; visits += n; }
    void print(const char* label) const {
        std::cout << label << " " << positions << " positions, " << visits << " visits\n";
    }
};
}

int main(int argc, char **argv) {
    using namespace autoplay::book;
    bool audit = argc == 2 && std::string_view(argv[1]) == "--deep";
    if (argc > 1 && !audit) return 2;
    const auto& london = *find(Slot::White, "london");
    const auto ticket = chess::currentTicket();
    Counts book, setup, fallback;
    size_t visits, compared = 0, gap = 0, skipped = 0;
    std::string fen;
    while (std::cin >> visits && std::getline(std::cin >> std::ws, fen)) {
        autoplay::Board board;
        if (!visits || !autoplay::readBoard(fen, board) || board.turn ||
            board.moveNumber > 10 || !chess::validPosition(fen.c_str())) return 2;
        auto exact = lookup(london, fen);
        std::string move = exact ? exact->uci :
            chess::checkedOpening(ticket, fen, candidates(london, board), 90);
        if (move.empty()) {
            fallback.add(visits);
            continue;
        }
        std::string after;
        autoplay::Decision decision;
        if (!chess::inspectMove(fen.c_str(), move.c_str(), decision, after)) {
            std::cerr << "Illegal reply " << move << " in " << fen << '\n';
            return 1;
        }
        (exact ? book : setup).add(visits);
        if (!audit || exact) continue;
        // A deeper comparison is a diagnostic only. The two searches can
        // disagree even for a good move, especially on a time limit.
        auto root = chess::search(ticket, fen, 13, 3500, 1, 160, false, true);
        auto child = chess::search(ticket, after, 12, 3500, 1, 150, false, true);
        if (!root.count || !child.count || root.lines[0].isMate || child.lines[0].isMate) {
            ++skipped;
            continue;
        }
        ++compared;
        if (move != root.lines[0].move && root.lines[0].score + child.lines[0].score > 45) ++gap;
    }
    book.print("Book");
    setup.print("Setup");
    fallback.print("Engine");
    if (audit) std::cout << gap << " of " << compared << " setup comparisons over 45 cp, "
                         << skipped << " unavailable\n";
    return std::cin.eof() && (book.positions || setup.positions || fallback.positions) ? 0 : 2;
}
