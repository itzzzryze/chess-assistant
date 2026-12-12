#include "../../AutoPlay/BoardHistory.h"
#include <iostream>
#include <sstream>
#include <vector>

// The two engines can format an unused en passant target differently. All
// legal moves and the other five FEN fields must agree on every position.
static std::string withoutEp(std::string fen) {
    auto field = fen.find(' ');
    for (int i = 0; i < 2; ++i) field = fen.find(' ', field + 1);
    auto end = fen.find(' ', field + 1);
    if (field == fen.npos || end == fen.npos) return {};
    return fen.erase(field, end - field);
}

static std::string moves(const std::string& fen) {
    char out[256 * 6]{};
    int n = chess::legalMoves(fen.c_str(), out, 256);
    std::vector<std::string> list;
    for (int i = 0; i < n; ++i) list.emplace_back(out + 6 * i);
    std::sort(list.begin(), list.end());
    std::string joined;
    for (const auto& m : list) {
        if (!joined.empty()) joined += ' ';
        joined += m;
    }
    return joined;
}

int main() {
    std::string line, initial, plays, prev;
    autoplay::BoardHistory every, alternating;
    autoplay::Game players[2];
    int positions = 0, pairs = 0, games = 0;
    while (std::getline(std::cin, line)) {
        std::istringstream input(line);
        std::string game, index, fen, move, expected, legal, encoded;
        for (auto *field : {&game, &index, &fen, &move, &expected, &legal, &encoded})
            if (!std::getline(input, *field, '\t')) return 2;
        const int ply = std::stoi(index);
        #define REQUIRE(expr) do { if (!(expr)) { std::cerr << "Mismatch in game " << game << " ply " << index \
            << " at " << fen << " move " << move << " (" << #expr << ")\n"; return 1; } } while (false)
        if (!ply) {
            ++games;
            initial = fen;
            plays.clear();
            prev = fen;
            every = {};
            alternating = {};
            players[0] = players[1] = {};
            if (initial == autoplay::Initial) {
                auto start = initial.substr(0, initial.find(' '));
                REQUIRE(every.observe(start, 0, 0) == initial);
                REQUIRE(alternating.observe(start, 1, 0) == initial);
            }
        }
        ++positions;
        REQUIRE(chess::validPosition(fen.c_str()));
        REQUIRE(moves(fen) == legal);
        REQUIRE(moves(prev) == legal);
        std::string after;
        autoplay::Decision d;
        REQUIRE(chess::inspectMove(fen.c_str(), move.c_str(), d, after));
        REQUIRE(withoutEp(after) == withoutEp(expected));
        const auto placement = expected.substr(0, expected.find(' '));
        REQUIRE(chess::nextPosition(fen.c_str(), placement.c_str()) == after);
        plays += move + ' ';
        auto decoded = chess::decodeHistory(initial.c_str(), encoded.c_str());
        REQUIRE(decoded.moves == plays && withoutEp(decoded.position) == withoutEp(expected));
        if (initial == autoplay::Initial) {
            auto position = every.observe(placement, (ply / 4) % 2, ply + 1);
            REQUIRE(every.ready() && every.player() == 0 && !every.newGame);
            REQUIRE(withoutEp(position) == withoutEp(expected));
            if (ply % 2 == 1) {
                ++pairs;
                auto pair = alternating.observe(placement, 0, ply + 1);
                REQUIRE(alternating.ready() && alternating.player() == 1 && !alternating.newGame);
                REQUIRE(withoutEp(pair) == withoutEp(expected));
            }
            autoplay::Board board;
            REQUIRE(autoplay::readBoard(position, board));
            for (int side : {0, 1}) {
                auto& player = players[side];
                REQUIRE(player.observe(board, side));
                REQUIRE(!player.observe(board, side));
                REQUIRE(player.completed == (ply + 2 - side) / 2);
                REQUIRE(player.manualOpening(5) == (player.completed < 5));
            }
        }
        prev = decoded.position;
        #undef REQUIRE
    }
    std::cout << games << " games, " << positions << " chess.js positions and " << pairs
              << " two-ply updates matched Stockfish and Auto Play\n";
    return positions ? 0 : 1;
}
