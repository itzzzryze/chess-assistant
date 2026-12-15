#pragma once

#include <array>
#include <string>
#include <cstdint>
#include <vector>
#include "AutoPlay/Tempo.h"

struct EngineLine {
    char move[8]{};
    bool hasScore = false;
    bool isMate = false;
    int score = 0;
    int changes = 0; // Different leading moves as the search deepened
    bool lateChange = false;
    int depth = 0;
};

namespace chess {

inline autoplay::Choices compareLines(const EngineLine *lines, int count) {
    autoplay::Choices result;
    if (!lines || count < 1) return result;
    result.changes = lines[0].changes;
    result.lateChange = lines[0].lateChange;
    if (count < 2 || !lines[0].hasScore || !lines[1].hasScore) return result;
    const auto& first = lines[0];
    const auto& second = lines[1];
    if (first.isMate || second.isMate) {
        result.ambiguity = first.isMate && second.isMate && (first.score > 0) == (second.score > 0) ? .6 : 0;
        result.onlyDefense = !first.isMate && first.score >= -150 && second.isMate && second.score < 0;
    } else {
        result.ambiguity = autoplay::stockfishAmbiguity(first.score, second.score);
        result.onlyDefense = first.score >= -120 && first.score <= 150 && second.score <= -250 &&
                             double(first.score) - second.score >= 180;
    }
    return result;
}

bool validPosition(const char *fen);
int legalMoves(const char *fen, char *out, int maxMoves);
bool inspectMove(const char *fen, const char *uci, autoplay::Decision& info, std::string& after);
std::string nextPosition(const char *previous, const char *placement, bool allowReply = false,
                         std::string *playedMove = nullptr);

struct History {
    std::string position;
    std::string moves;
};
// Validate the full TCN record. An incomplete update must not start a search
// on a prefix of the game or count as a completed manual move.
History decodeHistory(const char *start, const char *encoded);

struct Lines {
    std::array<EngineLine, 8> lines{};
    int count = 0;
};

// Searches are serialized by the caller. A new foreground turn can interrupt
// analysis and invalidate pending work without blocking UIKit.
using Ticket = std::uint64_t;
Ticket interrupt();
Ticket currentTicket();
// Ask this player search for its best result so far. Grading and opponent
// searches can share a ticket, but must never receive this request.
bool finishPlayerSearch(Ticket ticket);
Lines search(Ticket ticket, const std::string& fen, int depth, int elo, int multipv, int maxMillis,
             bool player = false);

// Each reply belongs to exactly one legal successor of the opponent's FEN.
// Uses the same serial worker and cancellation ticket as search().
struct Premove {
    std::string position;
    std::string move;
    bool onlyReply;
};
using Premoves = std::vector<Premove>;
Premoves preparePremoves(Ticket ticket, const std::string& fen);

} // namespace chess
