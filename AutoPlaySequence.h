#pragma once
#include "AutoPlay/Tempo.h"

// A completed touch only confirms delivery. Wait for a new board reading before
// deciding whether a tap-only selection needs one continuous drag.
class AutoPlaySequence {
public:
    enum class Step { Select, Place, Promote, Verify, Drag, Stop };

    explicit AutoPlaySequence(autoplay::Input input = autoplay::Input::Automatic)
        : step(input == autoplay::Input::Drag ? Step::Drag : Step::Select),
          mayRetry(input == autoplay::Input::Automatic) {}

    Step step;

    void observePosition(bool unchanged) {
        if (!unchanged) step = Step::Stop;
        else if (step == Step::Verify) observedUnchanged = true;
    }

    // A selected square may be redrawn as a different view mid-touch.
    // Require a new position sample before attempting a continuous drag.
    bool tapViewReplaced() {
        if (!mayRetry || (step != Step::Select && step != Step::Place)) return false;
        observedUnchanged = false;
        step = Step::Verify;
        return true;
    }

    void gestureEnded(bool promotion) {
        switch (step) {
            case Step::Select:
                step = Step::Place;
                break;
            case Step::Place:
            case Step::Drag:
                if (step == Step::Drag) mayRetry = false;
                step = promotion ? Step::Promote : Step::Verify;
                break;
            case Step::Promote:
                step = Step::Verify;
                break;
            default:
                break;
        }
    }

    void verificationExpired() {
        if (step != Step::Verify) return;
        step = observedUnchanged && mayRetry ? Step::Drag : Step::Stop;
        observedUnchanged = false;
    }

private:
    bool observedUnchanged = false;
    bool mayRetry;
};
