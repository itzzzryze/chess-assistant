#pragma once
#include "Position.h"
#include <string>

namespace autoplay::book {

// Persist IDs, never indices. Black's choice stays tied to White's first
// move even if two lines reach the same position in a different order.
enum class Slot { White, E4, D4, C4, Nf3, Unknown };
struct Opening {
    Slot slot;
    const char *id, *name, *aliases, *line;
    int begin, end;
};
struct Reply { const char *position, *uci, *san; };
#include "Repertoire.inc"

inline const Opening *find(Slot slot, std::string_view id) {
    for (const auto& item : catalog)
        if (item.slot == slot && item.id == id) return &item;
    return nullptr;
}

inline Slot firstMove(const Board& b) {
    if (b.turn != 1 || b.pieces != 32 || b.moveNumber != 1) return Slot::Unknown;
    Board start;
    readBoard(Initial, start);
    constexpr struct { Slot slot; int from, to; } moves[] = {
        {Slot::E4, 12, 28}, {Slot::D4, 11, 27}, {Slot::C4, 10, 26}, {Slot::Nf3, 6, 21}
    };
    for (auto m : moves) {
        auto pieces = start.squares;
        std::swap(pieces[m.from], pieces[m.to]);
        if (pieces == b.squares) return m.slot;
    }
    return Slot::Unknown;
}

// chess.js omits a double-push target if no pawn can take en passant.
// Some host FENs always include it. Preserve actionable targets and all
// castling rights. Ignore the two counters when matching transpositions.
inline std::string position(std::string_view fen, const Board& b) {
    auto ep = fen.find(' ', fen.find(' ') + 3) + 1;
    auto key = std::string(fen.substr(0, fen.find(' ', ep)));
    if (key[ep] != '-') {
        int file = key[ep] - 'a';
        int pawn = (b.turn ? 24 : 32) + file;
        char ours = b.turn ? 'p' : 'P';
        if ((!file || b.squares[pawn-1] != ours) && (file == 7 || b.squares[pawn+1] != ours))
            key.replace(ep, 2, "-");
    }
    return key;
}

inline const Reply *lookup(const Opening& opening, std::string_view fen) {
    Board board;
    if (!readBoard(fen, board) || board.moveNumber > 10 ||
        board.turn != (opening.slot != Slot::White)) return nullptr;
    auto key = position(fen, board);
    const auto *end = replies + opening.end;
    auto it = std::lower_bound(replies + opening.begin, end, key,
        [](const Reply& r, const std::string& k) { return r.position < k; });
    return it != end && it->position == key ? it : nullptr;
}
} // namespace autoplay::book
