#pragma once
#include <algorithm>
#include <cmath>

namespace autoplay {

struct BoardFrame {
    double x = 0, y = 0, width = 0, height = 0;

    bool usable() const {
        return width >= 80 && height >= 80 && std::isfinite(x + y + width + height) &&
               std::abs(width - height) <= .08 * width;
    }

    bool aligned(const BoardFrame& other) const {
        const double tolerance = std::min(2., width / 160.);
        return usable() && other.usable() &&
               std::abs(x - other.x) <= tolerance && std::abs(y - other.y) <= tolerance &&
               std::abs((x + width) - (other.x + other.width)) <= tolerance &&
               std::abs((y + height) - (other.y + other.height)) <= tolerance;
    }
};

// UIKit can lay out a new board several times, especially as the player
// rows appear. Compare with the first sample, so small steps cannot drift.
struct StableFrame {
    BoardFrame anchor;
    double since = 0;

    bool observe(BoardFrame frame, double now) {
        if (!anchor.aligned(frame)) {
            anchor = frame;
            since = now;
            return false;
        }
        return now - since >= .045;
    }
};

} // namespace autoplay
