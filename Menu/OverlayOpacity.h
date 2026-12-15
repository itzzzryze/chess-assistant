#pragma once
#include <algorithm>
#include <cmath>

namespace motion {
// Keep the user's individual levels intact while hiding or dimming the HUD.
struct OverlayOpacity {
    bool hidden = false;
    float master = 1;
    float arrows = .7f, labels = 1, opponentArrows = .7f, opponentLabels = 1;
    float bar = 1, grade = 1, button = 1, result = 1;
    float premove = 1, ring = 1, queue = 1, notices = 1;

    static float clamp(float value) {
        return std::isfinite(value) ? std::clamp(value, 0.f, 1.f) : 0.f;
    }
    float effective(float level) const {
        return hidden ? 0.f : clamp(master) * clamp(level);
    }
};
}
