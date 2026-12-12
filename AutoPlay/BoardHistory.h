#pragma once

#include <deque>
#include <string>
#include "Position.h"
#include "../StockfishBridge.h"

namespace autoplay {

// A practice board can provide piece placement without a turn indicator,
// move counters or castling rights. Keep those facts from verified chess
// moves. Never authorize a touch on an unconnected layout.
class BoardHistory {
    struct Entry {
        std::string fen;
        bool verified;
    };
    std::deque<Entry> history;
    std::string pending;
    double pendingSince = 0;
    int side = -1;

    static bool matches(const std::string& fen, const std::string& placement) {
        return fen.size() > placement.size() && fen[placement.size()] == ' ' &&
               fen.compare(0, placement.size(), placement) == 0;
    }

    std::string append(std::string fen, bool verified) {
        pending.clear();
        history.push_back({std::move(fen), verified});
        if (history.size() > 256) history.pop_front();
        return history.back().fen;
    }

    std::string begin(int lower) {
        history.clear();
        side = lower;
        newGame = true;
        return append(std::string(Initial), true);
    }

public:
    bool newGame = false;

    bool ready() const { return !history.empty() && history.back().verified; }
    int player() const { return side; }

    std::string observe(const std::string& placement, int lower, double now) {
        newGame = false;
        if (lower < 0 || lower > 1 || placement.empty()) return {};
        if (!history.empty() && matches(history.back().fen, placement)) {
            pending.clear();
            return history.back().fen;
        }
        if (!history.empty()) {
            const auto& last = history.back();
            auto next = chess::nextPosition(last.fen.c_str(), placement.c_str(), true);
            if (!next.empty()) return append(std::move(next), true);
            if (!last.verified) {
                // Upon joining midgame there is no reliable side to move.
                // A legal transition from either side resolves that ambiguity.
                auto other = last.fen;
                const auto turn = other.find(' ') + 1;
                other[turn] = other[turn] == 'w' ? 'b' : 'w';
                next = chess::nextPosition(other.c_str(), placement.c_str(), true);
                if (!next.empty()) return append(std::move(next), true);
            }
        }
        constexpr auto initialPlacement = Initial.substr(0, Initial.find(' '));
        if (placement == initialPlacement) return begin(lower);
        for (size_t i = history.size(); i > 0; --i) {
            if (!matches(history[i-1].fen, placement)) continue;
            history.resize(i);
            pending.clear();
            return history.back().fen;
        }
        if (history.empty()) {
            // The first user-visible frame can already include one or both
            // opening moves. Recover them before starting the opening count.
            auto first = chess::nextPosition(Initial.data(), placement.c_str(), true);
            if (!first.empty()) {
                begin(lower);
                return append(std::move(first), true);
            }
        }
        // Animations can momentarily produce a plausible but disconnected
        // layout. Give the previous history a chance to reconnect first.
        if (placement != pending) {
            pending = placement;
            pendingSince = now;
            return {};
        }
        if (now - pendingSince < 0.25) return {};
        int number = 1;
        if (!history.empty()) {
            Board before;
            if (readBoard(history.back().fen, before)) number = before.moveNumber;
        }
        if (side < 0) side = lower;
        for (int turn : {side, 1 - side}) {
            auto fen = placement + (turn ? " b - - 0 " : " w - - 0 ") + std::to_string(number);
            if (chess::validPosition(fen.c_str())) return append(std::move(fen), false);
        }
        return {};
    }
};

} // namespace autoplay
