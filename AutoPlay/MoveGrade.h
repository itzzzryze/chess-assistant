#pragma once
#include "../StockfishBridge.h"
#include "Position.h"
#include <cmath>

enum { Q_BRILLIANT, Q_GREAT, Q_BEST, Q_EXCELLENT, Q_GOOD, Q_BOOK, Q_FORCED,
       Q_INACC, Q_MISS, Q_MISTAKE, Q_BLUNDER, Q_COUNT };

// Inputs are expected score in percentage points, from the mover's side.
// A blue ! requires a unique, consequential first choice. A large pawn
// gap alone says little when every line wins, or every line loses.
inline int CHGradeMove(double before, double after, double runnerUpLoss, const autoplay::Decision& move,
                       bool first = true, double opponentLoss = 0) {
    const double loss = std::max(0., before - after);
    if (move.legal == 1) return Q_FORCED;
    if (move.mateInOne) return Q_BEST;
    if (move.familiar) return Q_BOOK;
    const double strength = std::clamp((move.practiceRating - 1000.) / 1400., 0., 1.);
    const double alternative = first ? before - runnerUpLoss : before;
    // The sacrifice must be sound and necessary to achieve the outcome.
    // Even a forced win can qualify if the other moves weren't already winning.
    if (move.materialOffer && !move.recapture && !move.promotion &&
        loss <= 2. - strength && after >= 43 + 4 * strength && alternative < 90)
        return Q_BRILLIANT;
    if (loss == 0) {
        const bool saves = before >= 43 && before <= 65 && alternative <= 30;
        const bool wins = before >= 70 && alternative <= 55;
        if (first && !move.recapture && !move.promotion && runnerUpLoss >= 14 + 8 * strength &&
            (saves || wins)) return Q_GREAT;
        return Q_BEST;
    }
    if (loss <= 2) return Q_EXCELLENT;
    if (loss <= 5) return Q_GOOD;
    if (loss <= 10) return Q_INACC;
    // Only credit a missed opportunity if the preceding error actually
    // created the win. An advantage that already existed is not a Miss.
    if (opponentLoss > 10 && before - opponentLoss < 70 && before >= 70 && after <= 55) return Q_MISS;
    return loss <= 20 ? Q_MISTAKE : Q_BLUNDER;
}

namespace grading {
// Fitted to annotated Lichess games. The configured practice rating is
// a proxy for playing strength, not a Chess.com account rating.
inline double expected(double pawns, int rating) {
    constexpr int centers[] = {1000, 1400, 1800, 2150, 2400};
    constexpr double slopes[] = {.23, .27, .31, .37, .41};
    rating = std::clamp(rating, centers[0], centers[4]);
    int i = 1;
    while (centers[i] < rating) ++i;
    const double fraction = double(rating - centers[i-1]) / (centers[i] - centers[i-1]);
    const double k = slopes[i-1] + fraction * (slopes[i] - slopes[i-1]);
    return 100. / (1. + std::exp(-k * pawns));
}

inline bool bookPosition(std::string_view fen) {
    static constexpr std::uint64_t keys[] = {
#include "ReviewPositions.inc"
    };
    // Stockfish generated the canonical six-field FEN for this legal move.
    fen = fen.substr(0, fen.rfind(' ', fen.rfind(' ') - 1));
    std::uint64_t key = 14695981039346656037ULL;
    for (unsigned char c : fen) key = (key ^ c) * 1099511628211ULL;
    return std::binary_search(std::begin(keys), std::end(keys), key);
}

struct Grade {
    int category = -1;
    double before = 0, after = 0;
};

struct Move {
    int player = -1, destination = -1;
    std::string uci;
    autoplay::Decision facts;
    chess::Lines prior;
    double opponentLoss = 0;

    Grade assess(const EngineLine *reply = nullptr) const {
        if (destination < 0) return {};
        if (facts.legal == 1 || facts.mateInOne || facts.familiar)
            return {CHGradeMove(100, 100, 0, facts), 100, 100};
        if (!prior.count || !prior.lines[0].hasScore) return {};
        auto points = [&](const EngineLine& line, int sign = 1) {
            if (line.isMate) return sign * line.score > 0 ? 100. : 0.;
            return expected(sign * line.score / 100., facts.practiceRating);
        };
        const auto& top = prior.lines[0];
        const double before = points(top);
        const auto& second = prior.lines[1];
        const bool reliable = top.depth >= 8 && prior.count > 1 && second.hasScore &&
                              top.depth == second.depth && !top.lateChange;
        const double gap = reliable ? before - points(second) : 0;
        double played = -1;
        for (int i = 0; i < prior.count; ++i) {
            const auto& line = prior.lines[i];
            if (line.hasScore && line.depth == top.depth && uci == line.move) {
                played = points(line);
                break;
            }
        }
        // Verify large drops with the new position. A shallow or incomplete
        // line should never flash a blunder and then change the game totals.
        if (played < 0 || before - played > 10) {
            if (!reply || !reply->hasScore) return {};
            played = std::max(played, points(*reply, -1));
            if (before - played > 10 && (reply->depth < 6 || top.depth < 6)) return {};
        }
        auto decision = facts;
        decision.materialOffer &= reliable;
        return {CHGradeMove(before, played, gap, decision, uci == top.move, opponentLoss), before, played};
    }
};

// Retain just the current position. Never attach a stale score to a
// takeback, a repeated callback, a two-ply jump or a replacement board.
struct Tracker {
    std::string fen;
    chess::Lines lines;
    int captureSquare = -1;
    double lastLoss = 0;

    Move advance(const std::string& next, int rating = 1700) {
        if (fen == next) return {};
        Move move;
        autoplay::Board a, b;
        if (autoplay::readBoard(fen, a) && autoplay::readBoard(next, b) && a.turn != b.turn &&
            (!a.hasCounters || !b.hasCounters || b.ply() == a.ply() + 1)) {
            const std::string placement = next.substr(0, next.find(' '));
            std::string after;
            if (!chess::nextPosition(fen.c_str(), placement.c_str(), false, &move.uci).empty() &&
                chess::inspectMove(fen.c_str(), move.uci.c_str(), move.facts, after)) {
                move.player = a.turn;
                move.destination = autoplay::square(move.uci[2], move.uci[3]);
                move.prior = lines;
                move.facts.practiceRating = rating;
                const int from = autoplay::square(move.uci[0], move.uci[1]);
                const bool piece = std::string_view("NBRQnbrq").find(a.squares[from]) != std::string_view::npos;
                move.facts.materialOffer = piece && move.facts.offeredToCapture &&
                    (move.facts.materialOffer || (rating < 1400 && move.facts.riskyExchange));
                move.facts.recapture = move.facts.capture && move.destination == captureSquare;
                move.facts.familiar = move.facts.moveNumber <= 10 && bookPosition(after);
                move.opponentLoss = lastLoss;
            }
        }
        captureSquare = move.facts.capture ? move.destination : -1;
        lastLoss = 0;
        fen = next;
        lines = {};
        return move;
    }
};
} // namespace grading
