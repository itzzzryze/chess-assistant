#pragma once

#include <array>
#include <string>
#include <cstdint>
#include "AutoPlay/Tempo.h"

struct EngineLine {
    char move[8]{};
    bool hasScore = false;
    bool isMate = false;
    int score = 0;
    int changes = 0; // Different leading moves as the search deepened
};

namespace chess {

bool validPosition(const char *fen);
int legalMoves(const char *fen, char *out, int maxMoves);
bool inspectMove(const char *fen, const char *uci, autoplay::Decision& info, std::string& after);
std::string nextPosition(const char *previous, const char *placement, bool allowReply = false);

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

} // namespace chess
