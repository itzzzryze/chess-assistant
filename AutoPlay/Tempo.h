#pragma once

#include <algorithm>
#include <cmath>

namespace autoplay {

// All intervals are seconds on a monotonic clock. A negative clock sample means
// unavailable. Zero is a real reading and must never be treated as "untimed".
constexpr double NoClock = -1;
constexpr double MaxThink = 120;
constexpr int HurrySeconds[] = {5, 10, 15, 30};

enum class Pace { Fixed, Natural };
enum class Input { Automatic, Tap, Drag };
enum class ClockSide { Auto, Below, Above, Off };
enum class Difficulty { Forced, Routine, Normal, Complex, Critical };

struct GestureTiming {
    int tapMs = 50;
    int nextTapMs = 150;
    int dragStartMs = 35;
    int dragStepMs = 18;
    static constexpr int DragSteps = 8;

    double delivery(Input input) const {
        return (input == Input::Drag ? dragStartMs + DragSteps * dragStepMs :
                                      2 * tapMs + nextTapMs) / 1000.0;
    }
};

inline constexpr GestureTiming QuickGesture{30, 60, 25, 12};

inline GestureTiming gestureTiming(double remaining) {
    if (remaining < 0 || remaining > 20) return {};
    if (remaining > 7) return {40, 90, 30, 15};
    return QuickGesture;
}

struct Choices {
    // 0 is a clear favourite, 1 means the top two options are equally plausible.
    double ambiguity = 0.5;
    int changes = 0;
    bool onlyDefense = false;
    bool lateChange = false;
};

struct Decision {
    int legal = 0;
    int moveNumber = 1;
    int pieces = 32;
    Choices choices;
    double observedGain = 0;
    double startingClock = NoClock;
    bool inCheck = false;
    bool givesCheck = false;
    bool capture = false;
    bool recapture = false;
    bool castle = false;
    bool promotion = false;
    bool mateInOne = false;
    bool takesQueen = false;
    bool queenTrade = false;
    bool riskyExchange = false;
    bool materialOffer = false;
    bool offeredToCapture = false; // a legal reply can take the moved piece
    bool familiar = false;
    bool multipleCaptures = false;
    bool spentHeavily = false;
    int practiceRating = 1700;
};

inline double stockfishAmbiguity(int firstCP, int secondCP) {
    return std::exp(-std::abs(double(firstCP) - secondCP) / 50.0);
}

inline double maiaAmbiguity(double first, double second) {
    if (!std::isfinite(first) || first <= 0 || !std::isfinite(second)) return 0.5;
    // The top two can be far apart even when the remaining probability is
    // spread over many plausible alternatives.
    return std::clamp(std::max(second / first, 1 - 2 * first), 0.0, 1.0);
}

inline bool simpleReply(const Decision& d) {
    // Qxd8+ Kxd8 is often routine despite the check and a large gap
    // to the next move. Keep unstable and ambiguous recaptures separate.
    if (d.moveNumber <= 12 && !d.riskyExchange && !d.promotion && !d.choices.lateChange &&
        (d.queenTrade || (d.takesQueen && d.recapture && !d.multipleCaptures))) return true;
    if (d.inCheck || d.givesCheck || d.promotion || d.riskyExchange || d.choices.onlyDefense ||
        d.choices.lateChange) return false;
    if (d.recapture) return !d.multipleCaptures && d.choices.changes < 3;
    return d.familiar || (d.castle && d.choices.changes < 2);
}

inline Difficulty difficulty(const Decision& d) {
    if (d.legal == 1) return Difficulty::Forced;
    if (d.mateInOne || simpleReply(d)) return Difficulty::Routine;
    if (d.materialOffer || (d.choices.onlyDefense && (d.inCheck || d.choices.lateChange)))
        return Difficulty::Critical;
    if (!d.riskyExchange && !d.choices.onlyDefense && !d.choices.changes &&
        d.choices.ambiguity < .045 && !d.inCheck && !d.promotion && !d.multipleCaptures)
        return Difficulty::Routine;
    double score = 0.46 * std::clamp(d.choices.ambiguity, 0.0, 1.0);
    score += 0.20 * std::clamp((d.legal - 5) / 30.0, 0.0, 1.0);
    score += std::min(0.15, 0.05 * d.choices.changes);
    if (d.choices.lateChange) score += .14;
    if (d.inCheck) score += 0.24;
    if (d.capture) score += 0.10;
    if (d.givesCheck) score += 0.08;
    if (d.promotion) score += 0.15;
    if (d.recapture && d.multipleCaptures) score += .08;
    if (d.moveNumber <= 6 && !d.inCheck && !d.promotion && !d.capture && !d.givesCheck &&
        !d.choices.lateChange && !d.choices.onlyDefense && !d.riskyExchange) score -= .20;
    // A wide evaluation gap can signal a single saving defense. Also allow
    // time for lines that offer material, even on a recapture square.
    if (d.choices.onlyDefense || d.riskyExchange)
        score = std::max(0.52, score + (d.choices.onlyDefense ? 0.42 : 0.32));
    if (score < 0.19) return Difficulty::Routine;
    if (score < 0.49) return Difficulty::Normal;
    if (score < 0.79) return Difficulty::Complex;
    return Difficulty::Critical;
}

struct Timing {
    Pace pace = Pace::Natural;
    double seconds = 5.0;
    double jitter = 0;
};

// The two quantiles vary the ordinary pause. Deadline::plan draws the
// occasional longer pause separately, once per decision.
inline double thinkTime(const Timing& t, Difficulty level, double u, double v) {
    const double seconds = std::clamp(t.seconds, 0.0, MaxThink);
    if (seconds == 0) return 0;
    u = std::clamp(u, 0.0, 1.0);
    v = std::clamp(v, 0.0, 1.0);
    if (t.pace == Pace::Fixed)
        return std::clamp(seconds + (2 * u - 1) * std::clamp(t.jitter, 0.0, 2.0), 0.0, MaxThink);
    if (level == Difficulty::Forced)
        return std::min(seconds * 0.10, 0.24) * (0.65 + 0.7 * u);
    double factor = 1.0;
    switch (level) {
        case Difficulty::Routine: factor = 0.18; break;
        case Difficulty::Complex: factor = 1.55; break;
        case Difficulty::Critical: factor = 2.15; break;
        default: break;
    }
    const double spread = std::exp(0.82 * (u + v - 1.0));
    return std::min(level == Difficulty::Routine ? 2.5 : MaxThink, seconds * factor * spread);
}

// Shorten even a custom pace that already fits the safety budget. In the
// study the bend is earlier in a five-minute game than in bullet. At 18s
// in 3+0 the target is about half its full-clock value. The separate hard
// budget below can be tighter, especially without a verified increment.
inline double pressureScale(double remaining, const Decision& d, int hurry) {
    if (remaining < 0 || !std::isfinite(remaining)) return 1;
    if (remaining <= hurry) return 0;
    const double base = d.startingClock > 0 ? d.startingClock : 180.;
    const double horizon = std::clamp(.25 * base, 15., 90.);
    const double usable = remaining - hurry;
    const double credit = std::clamp(d.observedGain, 0., 3.) * std::min(1., usable / 5.);
    return std::sqrt(std::min(1., (usable + credit) / horizon));
}

// Allocate more of the remaining clock to a difficult endgame decision than
// to an ordinary opening move. Leave time to deliver the gesture and to reply
// again, even if the user's chosen delay is longer than the entire clock.
inline double clockBudget(double remaining, const Decision& d, Difficulty level, int hurry = 5) {
    if (remaining < 0) return MaxThink;
    if (remaining <= hurry) return 0;
    const double moves = d.pieces <= 8 ? 20.0 : (d.moveNumber <= 10 ? 40.0 : 30.0);
    double weight = 1.0;
    if (level == Difficulty::Critical) weight = 1.85;
    else if (level == Difficulty::Complex) weight = 1.40;
    else if (level == Difficulty::Routine) weight = 0.61;
    else if (level == Difficulty::Forced) weight = 0.22;
    // Future touches and board updates use real time, even at zero delay.
    // Budget them before deciding how much of a short clock is free to spend.
    const double reserve = std::min(12.0, 1.0 + 0.045 * remaining) + moves * 0.24;
    double available = std::max(0.0, remaining - reserve) * weight / moves;
    // Spend only part of a recurring gain. Leave the low-clock reserve,
    // hurry threshold, desired delay and 10% ceiling in force.
    if (level != Difficulty::Forced && remaining > reserve) {
        // Avoid a cliff when the clock crosses the gesture reserve. An
        // increment is not credited until the position actually advances.
        const double credit = std::clamp((remaining - reserve) / 5., 0., 1.);
        available += .70 * credit * std::clamp(d.observedGain, 0., 10.) * std::min(1., weight);
    }
    // Natural timing has a first clock reading. Let the same 18 seconds
    // fund more play in bullet than in a five-minute game. Keep the
    // fixed-delay and unknown-start fallback independent of game length.
    available *= d.startingClock > 0 ? pressureScale(remaining, d, hurry)
                                     : std::min(1., (remaining - hurry) / 25.);
    return std::min({MaxThink, available, remaining * 0.10});
}

// Compare the spendable clock to the first reading in this game. The same
// remaining time can be comfortable in blitz and tight in a longer game.
inline double headroom(double remaining, const Decision& d, int hurry) {
    if (!std::isfinite(remaining) || remaining <= hurry) return 0;
    const double base = std::max(remaining, d.startingClock);
    const double gain = std::clamp(d.observedGain, 0., 10.);
    const double reserve = hurry + std::clamp(.065 * base, 5., 35.);
    const double fraction = (remaining - reserve) / (.52 * base);
    const double perMove = (remaining - reserve) / (d.pieces <= 8 ? 18 : d.moveNumber <= 10 ? 38 : 28);
    return std::clamp(std::min(fraction + gain * .04, (perMove + .55 * gain) / 2.5), 0., 1.);
}

inline double longChance(double remaining, const Decision& d, Difficulty level, int hurry) {
    if (level <= Difficulty::Routine || remaining <= hurry || d.mateInOne ||
        pressureScale(remaining, d, hurry) < .85) return 0;
    const double room = headroom(remaining, d, hurry);
    if (room < .25 || (d.moveNumber <= 6 && level == Difficulty::Normal)) return 0;
    const double difficultyWeight = level == Difficulty::Critical ? .10 : level == Difficulty::Complex ? .055 : 0;
    const double uncertainty = d.materialOffer || d.choices.onlyDefense ? .05 :
        .025 * std::clamp(d.choices.ambiguity, 0., 1.) + .025 * std::clamp(d.choices.changes / 3., 0., 1.);
    return std::min(.20, .05 + room * (difficultyWeight + uncertainty) * (d.spentHeavily ? .35 : 1.));
}

// Use the configured engine strength as a modest style control. It is not
// a conversion between engine ratings, Lichess ratings and FIDE titles.
inline double experience(const Decision& d) {
    return std::clamp((d.practiceRating - 1700.) / 600., -1., 1.);
}

inline double secondsPerDecision(double remaining, int hurry, const Decision& d) {
    const double moves = d.pieces <= 8 ? 20. : d.moveNumber <= 10 ? 40. : 30.;
    return std::max(0., remaining - hurry) / moves + .5 * std::clamp(d.observedGain, 0., 10.);
}

inline double extendedScale(double remaining, int hurry, const Decision& d, Difficulty level, double u) {
    const double scale = level == Difficulty::Critical ? 4.5 : level == Difficulty::Complex ? 3.6 : 2.8;
    if (level != Difficulty::Critical || d.spentHeavily ||
        !(d.materialOffer || d.choices.onlyDefense || d.choices.lateChange)) return scale;
    // Scale the rare tail by spendable seconds per future decision. Keep
    // the same hard clock cap even for an unusually high increment.
    const double perMove = secondsPerDecision(remaining, hurry, d);
    const double spare = std::clamp((perMove - 3.) / 12., 0., 1.);
    return scale + 9.5 * spare * headroom(remaining, d, hurry) * u * u;
}

// In Natural mode a turn begins when the position arrives. Searching is part
// of that time. Fixed mode preserves the old delay *after* analysis, subject to
// the same clock limit. A clock correction can shorten but never extend a turn.
struct Deadline {
    double due = 0;
    double share = 1;
    double extraFraction = 0;
    double ordinaryTarget = 0;
    bool limited = false;

    void start(double turn, double ready, Pace pace, double desired) {
        due = (pace == Pace::Natural ? turn : ready) + std::clamp(desired, 0.0, MaxThink);
        share = 1;
        extraFraction = 0;
        ordinaryTarget = 0;
        limited = false;
    }
    void plan(double turn, double ready, const Timing& t, Difficulty level, double u, double v,
              const Decision& d, double remaining, int hurry, double roll) {
        double desired = thinkTime(t, level, u, v);
        const bool natural = t.pace == Pace::Natural && t.seconds > 0;
        // A generous rapid clock should still matter once the ordinary
        // blitz target fits. Leave automatic replies and fixed timing alone.
        const double room = headroom(remaining, d, hurry);
        const double stretch = room * std::clamp((secondsPerDecision(remaining, hurry, d) - 6.) / 20., 0., 1.25);
        if (natural && level >= Difficulty::Normal) desired *= 1. + stretch;
        if (natural && level == Difficulty::Routine && simpleReply(d)) {
            const double typical = std::min(1.05, .18 * t.seconds);
            desired = typical * std::exp(.62 * (u + v - 1.));
            if (d.familiar) desired *= 1.12 - .34 * experience(d);
        }
        const double ordinary = desired;
        const bool extended = natural && roll < longChance(remaining, d, level, hurry);
        if (extended) {
            double scale = extendedScale(remaining, hurry, d, level, u);
            scale *= 1. + .30 * stretch;
            if (level >= Difficulty::Complex) scale *= 1. + .14 * experience(d);
            desired = std::max(desired, t.seconds * scale * (.78 + .55 * v));
        }
        start(turn, ready, t.pace, desired);
        // Keep variation even when the chosen typical time dwarfs the budget.
        // Use the same draw throughout this turn, including clock corrections.
        if (natural) {
            ordinaryTarget = ordinary;
            share = 0.5 + 0.25 * std::clamp(u + v, 0.0, 2.0);
            if (extended) {
                extraFraction = .085 + .07 * u;
                if (level >= Difficulty::Complex)
                    extraFraction *= 1. - .18 * std::max(0., -experience(d));
            }
            if (level >= Difficulty::Complex)
                share *= 1 + room * (level == Difficulty::Critical ? .65 : .30);
        }
    }
    void constrain(double turn, double now, double remaining, const Decision& d, Difficulty level, int hurry = 5) {
        if (remaining < 0 || !std::isfinite(remaining)) return;
        const double accounted = remaining + std::max(0.0, now - turn);
        double allowance = std::min(.10 * accounted, share * clockBudget(accounted, d, level, hurry));
        // Apply to the original target once, including a late first reading.
        // Polls never multiply an already shortened delay or add time back.
        const double scale = pressureScale(accounted, d, hurry);
        if (extraFraction > 0 && scale >= .85) {
            const double room = headroom(accounted, d, hurry);
            allowance = std::max(allowance, extraFraction * room * (accounted - hurry));
        } else if (ordinaryTarget > 0) allowance = std::min(allowance, ordinaryTarget * scale);
        const double cap = remaining <= hurry ? now :
            std::min(turn + allowance, now + remaining - hurry);
        if (cap < due) { due = cap; limited = true; }
    }
    double wait(double now) const { return std::max(0.0, due - now); }
};

inline int searchLimitMs(double remaining, const Decision& d, int hurry = 5) {
    if (remaining < 0 || !std::isfinite(remaining)) return 0; // use the configured depth
    if (remaining <= 2) return 30;
    if (remaining <= 5) return 55;
    if (remaining <= 10) return 80;
    const double budget = clockBudget(remaining, d, Difficulty::Normal, hurry);
    // Keep an increment or an endgame weight from buying a multi-second
    // search under pressure. Leave time to re-read the board and deliver.
    return int(std::clamp(650.0 * budget, 100.0, std::min(8000., 16. * remaining)));
}

// Natural time includes the search itself. A fast pace should not wait for
// an unrestricted deep search, even on an untimed practice board. Zero delay
// still means to play as soon as the chosen engine is ready.
inline int playerSearchMs(double remaining, const Decision& d, int hurry, Pace pace, double typical) {
    int fromClock = searchLimitMs(remaining, d, hurry);
    if (pace != Pace::Natural || !std::isfinite(typical) || typical <= 0) return fromClock;
    int fromPace = int(std::clamp(typical * 1000, 250.0, MaxThink * 1000));
    return fromClock ? std::min(fromPace, fromClock) : fromPace;
}

// The score, grade and player share a serial Stockfish worker. Zero means
// unrestricted in UCI, so an exhausted *timed* request must stay positive.
inline int queuedSearchMs(int limit, double queuedSeconds) {
    if (limit <= 0) return 0;
    return std::max(1, limit - int(std::clamp(queuedSeconds * 1000., 0., double(limit))));
}

// Give short delays fine control while still allowing full two-minute thinks.
inline double secondsFromSlider(double x) {
    x = std::clamp(x, 0.0, 1.0);
    if (x <= 0.4) return std::round(x * 125) / 10;
    if (x <= 0.7) return 5 + std::round((x - 0.4) * 100) / 2;
    return 20 + std::round((x - 0.7) * (100 / 0.3));
}

inline double sliderFromSeconds(double seconds) {
    seconds = std::clamp(seconds, 0.0, MaxThink);
    if (seconds <= 5) return seconds / 12.5;
    if (seconds <= 20) return 0.4 + (seconds - 5) / 50;
    return 0.7 + (seconds - 20) * 0.003;
}

// Use an indexed stepper alongside the slider so a long delay can still be
// set exactly with one hand, including on a narrow phone.
constexpr int MaxStep = 180;
inline int stepFromSeconds(double seconds) {
    seconds = std::clamp(seconds, 0.0, MaxThink);
    return int(std::round(seconds <= 5 ? seconds * 10 : seconds <= 20 ? 40 + seconds * 2 : 60 + seconds));
}
inline double secondsFromStep(int step) {
    step = std::clamp(step, 0, MaxStep);
    return step <= 50 ? step / 10.0 : step <= 80 ? (step - 40) / 2.0 : step - 60;
}

} // namespace autoplay
