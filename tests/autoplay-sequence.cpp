#include "../AutoPlaySequence.h"
#include <cassert>

using Step = AutoPlaySequence::Step;

static AutoPlaySequence tapMove(bool promotion = false) {
    AutoPlaySequence move;
    assert(move.step == Step::Select);
    move.gestureEnded(promotion);
    assert(move.step == Step::Place);
    move.observePosition(true);  // A selected piece still occupies the original square.
    move.gestureEnded(promotion);
    assert(move.step == (promotion ? Step::Promote : Step::Verify));
    return move;
}

int main() {
    // When the two taps only select a piece, retry exactly once as a drag.
    auto stuck = tapMove();
    stuck.observePosition(true);
    stuck.verificationExpired();
    assert(stuck.step == Step::Drag);
    stuck.gestureEnded(false);
    assert(stuck.step == Step::Verify);
    stuck.observePosition(true);
    stuck.verificationExpired();
    assert(stuck.step == Step::Stop);

    // A delayed board update wins over an earlier unchanged reading.
    auto accepted = tapMove();
    accepted.observePosition(true);
    accepted.observePosition(false);
    accepted.verificationExpired();
    assert(accepted.step == Step::Stop);

    // A reading made during selection cannot justify a blind retry.
    auto stale = tapMove();
    stale.verificationExpired();
    assert(stale.step == Step::Stop);

    AutoPlaySequence interrupted;
    interrupted.gestureEnded(false);
    interrupted.observePosition(false);
    interrupted.gestureEnded(false);
    assert(interrupted.step == Step::Stop);

    auto promotion = tapMove(true);
    promotion.gestureEnded(true);
    assert(promotion.step == Step::Verify);
    promotion.observePosition(false);
    assert(promotion.step == Step::Stop);
}
