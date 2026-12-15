#pragma once
#include "../StockfishBridge.h"

namespace autoplay {

// One native queue slot for an opponent turn. Preserve it across repeated
// engine callbacks, foreground refreshes and closing/reopening settings.
struct NativePremove {
    chess::Premove plan{};
    bool attempted = false;
    bool sent = false;
    double fallbackAt = 0;

    bool begin(const chess::Premove& candidate) {
        if (attempted || candidate.nativeResult.empty()) return false;
        plan = candidate;
        attempted = true;
        return true;
    }

    // Only call on a real position transition. The host can publish the
    // opponent move and premove together, or one at a time.
    bool advance(std::string_view fen, double time) {
        if (sent && !fallbackAt && plan.matches(fen)) {
            fallbackAt = time + .35;
            return false;
        }
        bool played = sent && chess::Premove::samePosition(plan.nativeResult, fen);
        *this = {};
        return played;
    }
};
} // namespace autoplay
