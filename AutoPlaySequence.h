#pragma once

// A completed touch only confirms delivery. Wait for a new board reading before
// deciding whether a tap-only selection needs one continuous drag.
class AutoPlaySequence {
public:
    enum class Step { Select, Place, Promote, Verify, Drag, Stop };

    Step step = Step::Select;

    void observePosition(bool unchanged) {
        if (!unchanged) step = Step::Stop;
        else if (step == Step::Verify) observedUnchanged = true;
    }

    void gestureEnded(bool promotion) {
        switch (step) {
            case Step::Select:
                step = Step::Place;
                break;
            case Step::Place:
            case Step::Drag:
                if (step == Step::Drag) triedDrag = true;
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
        step = observedUnchanged && !triedDrag ? Step::Drag : Step::Stop;
        observedUnchanged = false;
    }

private:
    bool observedUnchanged = false;
    bool triedDrag = false;
};
