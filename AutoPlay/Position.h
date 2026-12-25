#pragma once

#include <algorithm>
#include <array>
#include <string>
#include <string_view>

namespace autoplay {

constexpr std::string_view Initial = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

inline int square(char file, char rank) {
    return file >= 'a' && file <= 'h' && rank >= '1' && rank <= '8'
        ? file - 'a' + 8 * (rank - '1') : -1;
}

inline bool validMove(std::string_view text) {
    if (text.size() != 4 && text.size() != 5) return false;
    int from = square(text[0], text[1]), to = square(text[2], text[3]);
    if (from < 0 || to < 0 || from == to) return false;
    return text.size() == 4 ||
        ((text[3] == '1' || text[3] == '8') && std::string_view("qrbn").find(text[4]) != text.npos);
}

inline int color(char piece) { return !piece ? -1 : (piece >= 'a' ? 1 : 0); }

struct Board {
    std::array<char, 64> squares{};
    int turn = -1;
    int pieces = 0;
    int moveNumber = 1;
    int halfmoves = 0;
    int castling = 0;
    int enPassant = -1;
    bool hasCounters = false;

    int ply() const { return (moveNumber - 1) * 2 + turn; }

    bool sameTurn(const Board& other) const {
        return turn == other.turn && squares == other.squares;
    }

    // Keep an existing six-field record when the renderer briefly reports
    // just the first four fields. Accept newly supplied counters and never
    // collapse a repetition, a takeback or a change to legal move rights.
    bool covers(const Board& update) const {
        return sameTurn(update) && castling == update.castling && enPassant == update.enPassant &&
            (!update.hasCounters || (hasCounters && halfmoves == update.halfmoves &&
                                      moveNumber == update.moveNumber));
    }

    // A renderer can supply counters for the first time between the two
    // taps. Refresh analysis but let the verified gesture finish only if
    // the same ply and move rights are still present. Near a possible
    // fifty-move draw a change in the halfmove count matters too.
    bool sameInputPosition(const Board& update, int expectedMove) const {
        return sameTurn(update) && castling == update.castling && enPassant == update.enPassant &&
               update.hasCounters && update.moveNumber == (hasCounters ? moveNumber : expectedMove) &&
               halfmoves < 99 && update.halfmoves < 99;
    }

    bool initial() const {
        return turn == 0 && moveNumber == 1 && halfmoves == 0 && pieces == 32 &&
               std::string_view(squares.data(), 16) == "RNBQKBNRPPPPPPPP" &&
               std::string_view(squares.data() + 48, 16) == "pppppppprnbqkbnr";
    }
};

// Stockfish's Position::set assumes the GUI has already validated ranks,
// kings and castling rooks. Reject a partial board while pieces are animating.
inline bool readBoard(std::string_view fen, Board& result) {
    if (fen.size() > 128) return false;
    std::array<std::string_view, 6> f{};
    int count = 0;
    while (!fen.empty()) {
        auto space = fen.find(' ');
        if (count == 6 || !space) return false;
        f[count++] = fen.substr(0, space);
        if (space == fen.npos) break;
        fen.remove_prefix(space + 1);
    }
    if (count != 4 && count != 6) return false;
    Board b;
    int rank = 7, file = 0;
    int kings[2]{}, men[2]{}, pawns[2]{};
    bool digit = false;
    for (char p : f[0]) {
        if (p == '/') {
            if (file != 8 || rank == 0) return false;
            --rank;
            file = 0;
            digit = false;
        } else if (p >= '1' && p <= '8') {
            file += p - '0';
            if (digit || file > 8) return false;
            digit = true;
        } else {
            if (file >= 8 || std::string_view("KQRBNPkqrbnp").find(p) == fen.npos) return false;
            int c = color(p);
            if (++men[c] > 16) return false;
            if (p == 'p' || p == 'P') {
                if (rank == 0 || rank == 7 || ++pawns[c] > 8) return false;
            }
            if (p == 'K' || p == 'k') ++kings[c];
            b.squares[rank * 8 + file++] = p;
            ++b.pieces;
            digit = false;
        }
    }
    if (rank || file != 8 || kings[0] != 1 || kings[1] != 1) return false;
    if (f[1] != "w" && f[1] != "b") return false;
    b.turn = f[1] == "b";
    if (f[2] != "-") {
        for (char c : f[2]) {
            auto k = std::string_view("KQkq").find(c);
            if (k == fen.npos || (b.castling & (1 << k))) return false;
            b.castling |= 1 << k;
            const int home = k > 1 ? 56 : 0;
            if (b.squares[home + 4] != (home ? 'k' : 'K') ||
                b.squares[home + (k % 2 ? 0 : 7)] != (home ? 'r' : 'R')) return false;
        }
    }
    if (f[3] != "-" && (f[3].size() != 2 || square(f[3][0], f[3][1]) < 0 ||
                       f[3][1] != (b.turn ? '3' : '6'))) return false;
    if (f[3] != "-") {
        // Stockfish omits uncapturable double pushes. Other views include
        // the target. Preserve it if even a pseudo-legal capture is possible.
        int file = f[3][0] - 'a';
        int pawn = (b.turn ? 24 : 32) + file;
        char ours = b.turn ? 'p' : 'P';
        if ((file && b.squares[pawn - 1] == ours) || (file < 7 && b.squares[pawn + 1] == ours))
            b.enPassant = square(f[3][0], f[3][1]);
    }
    if (count == 6) {
        b.hasCounters = true;
        auto counter = [](std::string_view s) {
            if (s.empty() || s.size() > 6) return -1;
            int n = 0;
            for (char c : s) {
                if (c < '0' || c > '9') return -1;
                n = n * 10 + c - '0';
            }
            return n;
        };
        b.halfmoves = counter(f[4]);
        b.moveNumber = counter(f[5]);
        if (b.halfmoves < 0 || b.moveNumber < 0) return false;
        b.moveNumber = std::max(b.moveNumber, 1);
    }
    result = b;
    return true;
}

inline bool coversRecord(std::string_view before, std::string_view update) {
    Board a, b;
    return readBoard(before, a) && readBoard(update, b) && a.covers(b);
}

// The game model may briefly publish an empty list or a shorter prefix
// during a redraw. Don't authorize input from the old board in that gap.
// A real reset or takeback needs a second matching, explicit reading.
struct MoveRecordGuard {
    size_t acceptedSize = 0;
    double pendingSince = -1;
    std::string pending;

    bool accept(bool present, std::string_view moves, double now) {
        if (moves.size() < acceptedSize) {
            if (!present) { pendingSince = -1; return false; }
            if (pendingSince < 0 || moves != pending) {
                pending = moves;
                pendingSince = now;
                return false;
            }
            if (now - pendingSince < .18) return false;
        }
        acceptedSize = moves.size();
        pendingSince = -1;
        pending.clear();
        return true;
    }
};

// Count the player's completed moves, never screen redraws or opponent moves.
// A full FEN also makes joining a game on move 12 work. Some board snapshots
// omit counters entirely, so keep a transition count until real counters arrive.
struct Game {
    Board board;
    int player = -1;
    int completed = 0;
    int lastCapture = -1;
    bool numbered = false;
    bool skipped = false;

    bool ourTurn() const { return player >= 0 && board.turn == player; }
    bool manualOpening(int opening) const { return completed < opening; }

    bool observe(const Board& b, int us) {
        const bool changed = player != us || !b.sameTurn(board);
        if (us != player || b.initial()) {
            completed = 0;
            numbered = false;
            lastCapture = -1;
        }
        if (b.hasCounters && b.moveNumber > 1) numbered = true;
        int fromFen = b.moveNumber - 1 + (us == 0 && b.turn == 1);
        if ((b.hasCounters && numbered) || player != us || board.turn == -1 || b.initial()) completed = fromFen;
        else if (changed && ourTurn() && board.squares != b.squares) ++completed;

        if (changed) {
            lastCapture = -1;
            if (us == player && board.turn != us && b.turn == us && b.pieces == board.pieces - 1) {
                for (int i = 0; i < 64; ++i)
                    if (color(board.squares[i]) == us && color(b.squares[i]) == 1 - us)
                        lastCapture = i;
            }
            skipped = false;
        }
        player = us;
        board = b;
        return changed;
    }
};

} // namespace autoplay
