#pragma once
#include "../StockfishBridge.h"
#include "Position.h"
#include <cmath>

enum { Q_BRILLIANT, Q_GREAT, Q_CRITICAL, Q_BEST, Q_EXCELLENT, Q_GOOD, Q_BOOK, Q_FORCED,
       Q_INACC, Q_MISS, Q_MISTAKE, Q_BLUNDER, Q_COUNT };

// Local grades use the played move and change in estimated winning chances.
inline int CHGradeMove(double before, double after, double runnerUpGap, const autoplay::Decision& move) {
    double loss = before - after;
    if (move.legal == 1) return Q_FORCED;
    if (move.familiar && loss <= 2) return Q_BOOK;
    if (loss <= .5) {
        if (move.materialOffer && after >= 45) return Q_BRILLIANT;
        if (runnerUpGap >= 1.5) return move.inCheck || move.riskyExchange ? Q_CRITICAL : Q_GREAT;
        return Q_BEST;
    }
    if (loss <= 2) return Q_EXCELLENT;
    if (loss <= 5) return Q_GOOD;
    if (before >= 75 && after >= 40 && after <= 55) return Q_MISS;
    if (loss <= 10) return Q_INACC;
    return loss <= 20 ? Q_MISTAKE : Q_BLUNDER;
}

namespace grading {
// All scores here are relative to the mover. A new search after a move
// reports the opponent's perspective, so only that score needs negating.
inline double pawns(const EngineLine& line) {
    return line.isMate ? (line.score > 0 ? 100. : -100.) : line.score / 100.;
}
inline double win(double score) { return 100. / (1. + std::exp(-.368208 * score)); }

struct Grade {
    int category = -1;
    double before = 0, after = 0;
};

struct Move {
    int player = -1, destination = -1;
    std::string uci;
    autoplay::Decision facts;
    chess::Lines prior;

    Grade assess(const EngineLine *reply = nullptr) const {
        if (destination < 0) return {};
        if (facts.legal == 1) return {Q_FORCED, 100, 100};
        if (facts.mateInOne) return {Q_BEST, 100, 100};
        if (facts.familiar) return {Q_BOOK, 100, 100};
        if (!prior.count || !prior.lines[0].hasScore) return {};
        double best = pawns(prior.lines[0]);
        double gap = prior.count > 1 && prior.lines[1].hasScore ? best - pawns(prior.lines[1]) : 0.;
        auto grade = [&](double played) -> Grade {
            return {CHGradeMove(win(best), win(played), gap, facts), win(best), win(played)};
        };
        for (int i = 0; i < prior.count; ++i)
            if (prior.lines[i].hasScore && uci == prior.lines[i].move) return grade(pawns(prior.lines[i]));
        if (reply && reply->hasScore) return grade(-pawns(*reply));
        return {};
    }
};

// Retain just the current position. Never attach a stale score to a
// takeback, a repeated callback, a two-ply jump or a replacement board.
struct Tracker {
    std::string fen;
    chess::Lines lines;

    Move advance(const std::string& next) {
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
            }
        }
        fen = next;
        lines = {};
        return move;
    }
};
} // namespace grading
