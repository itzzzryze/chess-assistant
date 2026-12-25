#pragma once

#include <cmath>
#include <string_view>
#include <vector>
#include "Tempo.h"

namespace autoplay {

// Only accept a complete time field. A rating, the move list and a label such
// as "Play 3:00" are not clocks. Plain seconds need an explicit timer role.
inline double parseClock(std::string_view text, bool timerRole = false) {
    auto number = [](std::string_view s, size_t maxWidth) {
        if (s.empty() || s.size() > maxWidth) return -1;
        int n = 0;
        for (char c : s) {
            if (c < '0' || c > '9') return -1;
            n = n * 10 + c - '0';
        }
        return n;
    };
    if (text.empty() || text.size() > 16) return NoClock;
    if (timerRole && text.back() == 's') text.remove_suffix(1);
    double fraction = 0;
    const auto point = text.find_first_of(".,");
    if (point != text.npos) {
        const auto sub = text.substr(point + 1);
        int n = number(sub, 3);
        if (n < 0) return NoClock;
        fraction = n / (sub.size() == 1 ? 10.0 : sub.size() == 2 ? 100.0 : 1000.0);
        text = text.substr(0, point);
    }
    const auto last = text.rfind(':');
    if (last == text.npos) {
        int seconds = number(text, 2);
        return timerRole && seconds >= 0 && seconds < 60 ? seconds + fraction : NoClock;
    }
    auto ss = text.substr(last + 1);
    const int seconds = number(ss, 2);
    if (ss.size() != 2 || seconds < 0 || seconds >= 60) return NoClock;
    auto hm = text.substr(0, last);
    const auto first = hm.find(':');
    int hours = 0;
    if (first != hm.npos) {
        hours = number(hm.substr(0, first), 2);
        hm = hm.substr(first + 1);
        if (hours < 0 || hours > 23 || hm.size() != 2) return NoClock;
    }
    if (timerRole && hm.empty()) return seconds + fraction; // compact ":09"
    const int minutes = number(hm, 3);
    if (minutes < 0 || (first != hm.npos && minutes >= 60)) return NoClock;
    return hours * 3600 + minutes * 60 + seconds + fraction;
}

// Accessibility values can spell out the units. Match a full duration in
// descending unit order and never scan a sentence for arbitrary numbers.
inline double spokenClock(std::string_view text) {
    if (text.empty() || text.size() > 96) return NoClock;
    auto spaces = [&]() {
        while (!text.empty() && text.front() == ' ') text.remove_prefix(1);
    };
    auto eat = [&](std::string_view word) {
        if (text.substr(0, word.size()) != word) return false;
        text.remove_prefix(word.size());
        return true;
    };
    spaces();
    int previous = 3601;
    double total = 0;
    while (!text.empty()) {
        auto end = text.find(' ');
        if (end == text.npos || end == 0) return NoClock;
        auto number = text.substr(0, end);
        text.remove_prefix(end);
        spaces();
        int scale;
        if (eat("hours") || eat("hour") || eat("hrs") || eat("hr") ||
            eat("stunden") || eat("stunde") || eat("std.")) scale = 3600;
        else if (eat("minutes") || eat("minuten") || eat("minute") ||
                 eat("mins") || eat("min.") || eat("min")) scale = 60;
        else if (eat("seconds") || eat("second") || eat("secs") || eat("sec") ||
                 eat("sekunden") || eat("sekunde") || eat("sek.") || eat("sek")) scale = 1;
        else return NoClock;
        if (scale >= previous || (scale > 1 && number.find_first_of(".,") != number.npos)
            || number.find_first_not_of("0123456789.,") != number.npos) return NoClock;
        double value = parseClock(number, true);
        if (value < 0 || (scale == 3600 && value > 23)) return NoClock;
        total += scale * value;
        previous = scale;
        if (text.empty()) break;
        if (text.front() != ',' && text.front() != ' ') return NoClock;
        bool comma = eat(",");
        spaces();
        if (comma && text.empty()) return NoClock;
        if (eat("and ") || eat("und ")) { spaces(); if (text.empty()) return NoClock; }
    }
    return previous < 3601 ? total : NoClock;
}

struct ClockCandidate {
    double seconds;
    bool below;
    bool timerRole;
    double distance; // distance from the edge of the board, in square widths
    double x;        // normalized center relative to the board
};

inline bool useLowerClock(ClockSide side, int player, bool flipped) {
    if (side == ClockSide::Below) return true;
    if (side == ClockSide::Above) return false;
    return player == (flipped ? 1 : 0);
}

// A pair of clocks on opposite sides in the same column is stronger evidence
// than a timer-shaped label by itself. Never fall back to the opposing side.
inline int selectClock(const std::vector<ClockCandidate>& labels, ClockSide side,
                       int player, bool flipped) {
    if (side == ClockSide::Off || (player != 0 && player != 1)) return -1;
    const bool lower = useLowerClock(side, player, flipped);
    int choice = -1;
    double best = -100, runner = -100;
    for (size_t i = 0; i < labels.size(); ++i) {
        const auto& c = labels[i];
        if (c.below != lower || c.seconds < 0 || !std::isfinite(c.seconds)) continue;
        bool pair = false;
        for (auto& other : labels) {
            if (other.below != lower && other.seconds >= 0 &&
                std::abs(other.x - c.x) < 0.16 && std::abs(other.distance - c.distance) < 1.4) {
                pair = true;
                break;
            }
        }
        if (side == ClockSide::Auto && !pair && !c.timerRole) continue;
        const double score = (c.timerRole ? 4 : 0) + (pair ? 3 : 0) - c.distance;
        if (choice >= 0 && c.seconds == labels[choice].seconds &&
            std::abs(c.x - labels[choice].x) < 0.05 &&
            std::abs(c.distance - labels[choice].distance) < 0.25) {
            // Accessibility and visible text can describe the same clock.
            if (score > best) { best = score; choice = int(i); }
        } else if (score > best) {
            runner = best;
            best = score;
            choice = int(i);
        } else runner = std::max(runner, score);
    }
    return best - runner >= 0.45 ? choice : -1;
}

// A fresh visual reading is authoritative. When a running label disappears
// or stalls, never give that turn extra time. This estimate lives for one turn
// only and is never presented as a live clock reading.
struct TurnClock {
    double sample = NoClock;
    double sampledAt = 0;
    bool visible = false;
    double previousLimit = NoClock;

    double estimate(double now) const {
        return sample < 0 ? NoClock : std::max(0.0, sample - std::max(0.0, now - sampledAt));
    }

    double update(double now, double value) {
        visible = value >= 0 && std::isfinite(value);
        if (visible) previousLimit = NoClock;
        if (visible && value != sample) {
            sample = value;
            sampledAt = now;
        }
        return estimate(now);
    }

    // At a turn boundary UIKit can replace the timer. A recent short clock
    // can cap this turn's budget, but cannot prove expiry, earn increment,
    // or satisfy Require a clock. Never charge the opponent's thinking time.
    double budget(double now, double turnStart) const {
        if (sample >= 0 || previousLimit < 0) return estimate(now);
        return std::max(.01, previousLimit - std::max(0., now - turnStart));
    }
};

// Estimate the time actually gained between a confirmed gesture and the next
// turn. The gesture and any delay before the next reading reduce this estimate.
// Ignore one-off corrections and never use a countdown estimate as evidence.
class ClockGains {
    double before = NoClock;
    int completed = -1;
    double gains[3]{};
    int count = 0;

public:
    void confirmed(int moves, double readingBeforeGesture) {
        if (!(readingBeforeGesture > 0) || !std::isfinite(readingBeforeGesture)) {
            *this = {};
            return;
        }
        before = readingBeforeGesture;
        completed = moves;
    }

    double shortLimit(int moves) const {
        return moves == completed && before > 0 && before <= 60 ? before : NoClock;
    }

    void nextTurn(int moves, double observed) {
        const double gain = observed - before;
        if (moves != completed || before < 0 || !std::isfinite(gain) || gain < .5 || gain > 31) {
            *this = {};
            return;
        }
        before = NoClock;
        gains[0] = gains[1];
        gains[1] = gains[2];
        gains[2] = gain;
        count = std::min(count + 1, 3);
    }

    double amount() const {
        if (count < 3 || before >= 0) return 0;
        const auto range = std::minmax_element(gains, gains + 3);
        if (*range.second - *range.first > 1.25) return 0;
        return std::min(10.0, *range.first);
    }
};

} // namespace autoplay
