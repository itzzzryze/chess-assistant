#pragma once

#include <algorithm>
#include <array>
#include <functional>
#include <string>
#include <string_view>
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
             bool player = false, bool completedOnly = false);
// Full-strength analysis with all reported candidates from one depth.
Lines review(Ticket ticket, const std::string& fen, int depth, int maxMillis);

// Evaluate development goals against an unrestricted Stockfish move.
// Empty means the selected engine should handle this position.
std::string checkedOpening(Ticket ticket, const std::string& fen,
                           const std::vector<std::string>& candidates, int maxMillis);

// A score belongs to the current position, never a chosen move. Positive
// values favor White even when Black is the player or the side to move.
struct PositionScore {
    bool available = false;
    double whitePawns = 0;
    int whiteMate = 0;
    int depth = 0;
};
PositionScore evaluatePosition(Ticket ticket, const std::string& fen, bool refine);

// Each reply belongs to exactly one legal successor of the opponent's FEN.
// Uses the same serial worker and cancellation ticket as search().
struct Premove {
    std::string position;
    std::string move;
    bool onlyReply;
    std::string label;
    std::string nativeResult; // empty if the gesture is unsafe before the turn
    bool matches(std::string_view fen) const { return samePosition(position, fen); }
    static bool samePosition(std::string_view position, std::string_view fen) {
        // Match all available fields. Four-field snapshots have no move counters,
        // but side, castling rights and en passant must still match exactly.
        if (position == fen) return true;
        if (std::count(fen.begin(), fen.end(), ' ') != 3) return false;
        return position.size() > fen.size() && position[fen.size()] == ' ' &&
               position.compare(0, fen.size(), fen) == 0;
    }
};
using Premoves = std::vector<Premove>;
using PlanUpdate = std::function<void(const Premoves&, const std::string&)>;
// Score one position from the opponent's perspective before considering retakes.
int triggerRank(const Lines& forecast, std::string_view move, bool opening);
// Independently verify the safety of a list of hypothetical opponent moves.
Premoves verifiedReplies(Ticket ticket, const std::string& fen,
                         const std::vector<std::string>& triggers, const PlanUpdate& update = {});
Premoves preparePremoves(Ticket ticket, const std::string& fen, const PlanUpdate& update = {});

} // namespace chess
