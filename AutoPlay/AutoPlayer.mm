#import "AutoPlayer.h"
#import "OpeningChoices.h"
#import "BoardInput.h"
#import "PlayerClock.h"
#include "Position.h"
#include "OpeningPlan.h"
#include "NativePremove.h"
#import "../engine.h"

using namespace autoplay;

namespace {
double now() { return NSProcessInfo.processInfo.systemUptime; }
double quantile() { return double(arc4random_uniform(1000000)) / 1000000; }

NSString *levelName(Difficulty level) {
    switch (level) {
        case Difficulty::Forced: return @"Only move";
        case Difficulty::Routine: return @"Routine";
        case Difficulty::Normal: return @"Normal";
        case Difficulty::Complex: return @"Close choices";
        case Difficulty::Critical: return @"Critical";
    }
}

NSString *displayClock(double value) {
    NSInteger t = NSInteger(value);
    if (t >= 3600) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)t/3600, (long)t/60%60, (long)t%60];
    if (t < 10) return [NSString stringWithFormat:@"0:%04.1f", value];
    return [NSString stringWithFormat:@"%ld:%02ld", (long)t/60, (long)t%60];
}

NSString *durationText(double seconds) {
    if (seconds <= 0) return @"0 s";
    if (seconds < .1) return @"<0.1 s";
    if (seconds >= 10 || floor(seconds) == seconds) return [NSString stringWithFormat:@"%.0f s", seconds];
    return [NSString stringWithFormat:@"%.1f s", seconds];
}
} // namespace

@implementation CHAutoPlayer {
    __weak UIView *_board;
    BOOL _flipped;
    NSString *_fen;
    Game _game;
    book::Slot _slot;
    NSString *_bookStatus;
    CHPlayerClock *_reader;
    TurnClock _clock;
    ClockGains _gains;
    double _beforeGesture, _startingClock;
    BOOL _spentHeavily;
    ClockSide _lastSource;
    NSString *_primary, *_alternative;
    chess::Premoves _premoves;
    NativePremove _native;
    CHBoardInput *_nativeInput;
    Choices _choices;
    BOOL _menu, _once, _early, _waiting, _noMove;
    BOOL _suspended, _needsFresh, _resumePlan, _resumeDrag, _ownsIdleTimer;
    double _resumeAfter;
    double _turnStart, _countdownStart, _waitForStableBoard;
    StableFrame _frameCheck;
    __weak UIWindow *_turnWindow;
    BOOL _retryLayout;
    NSUInteger _readings, _retryAtReading;
    Deadline _deadline;
    Decision _decision;
    Difficulty _level;
    NSUInteger _generation, _planRequest;
    NSString *_planned;
    std::string _expectedFen;
    Board _expected;
    CHBoardInput *_input;
    NSHashTable<UITouch *> *_heldTouches;
    NSString *_stopReason;
}

- (instancetype)init {
    if ((self = [super init])) {
        _options = [CHAutoOptions new];
        [_options load:NSUserDefaults.standardUserDefaults];
        _reader = [CHPlayerClock new];
    }
    return self;
}

- (BOOL)eligible {
    UIView *board = _board;
    return !_suspended && board.window && _game.ourTurn() && _validBoard &&
           _validBoard(board, _game.player, _flipped, _fen) &&
           UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}

- (double)clockValue {
    return [_reader readBoard:_board player:_game.player flipped:_flipped side:_options.clockSide];
}

- (NSString *)clockText {
    if (_options.clockSide == ClockSide::Off) return @"Clock adjustment off";
    if (!_board.window) return @"No board in view";
    double value = [self clockValue];
    if (value < 0) {
        if (_lastSource == _options.clockSide && _clock.sample >= 0) return @"Clock hidden · using the last reading";
        if (!_options.requireClock && _lastSource == _options.clockSide && _clock.previousLimit > 0)
            return @"Clock hidden · short time limit";
        return _options.requireClock ? @"No reading · check the clock location" : @"Clock unavailable · using your pace";
    }
    NSString *limit = value == 0 ? @"  ·  Expired" : value <= _options.hurrySeconds ? @"  ·  No delay" :
        _options.pace == Pace::Natural && _lastSource == _options.clockSide && _gains.amount() > 0
        ? @"  ·  Increment" : @"";
    return [NSString stringWithFormat:@"Your clock  %@  ·  %@%@", displayClock(value), _reader.below ? @"Below" : @"Above", limit];
}

- (double)remaining {
    if (_lastSource != _options.clockSide) {
        _lastSource = _options.clockSide;
        _clock = {};
        _gains = {};
        _startingClock = NoClock;
    }
    if (_options.clockSide == ClockSide::Off) return NoClock;
    const double time = now();
    double remaining = _clock.update(time, [self clockValue]);
    if (_startingClock <= 0 && _clock.visible && remaining > 0) _startingClock = remaining;
    return _clock.budget(time, _turnStart);
}

- (Timing)timing {
    return {_options.pace, _options.pace == Pace::Natural ? _options.typicalTime : _options.fixedDelay,
            _options.jitterEnabled ? _options.jitter : 0};
}

- (Decision)turnInfo {
    Decision d;
    if (_practiceRating) d.practiceRating = _practiceRating();
    d.spentHeavily = _spentHeavily;
    d.moveNumber = _game.completed + 1;
    if (_game.board.pieces) d.pieces = _game.board.pieces;
    if (_options.pace == Pace::Natural && _lastSource == _options.clockSide) {
        d.observedGain = _gains.amount();
        d.startingClock = _startingClock;
    }
    return d;
}

- (NSString *)timingPreview {
    Timing t = [self timing];
    double remaining = [self clockValue];
    if (remaining < 0 && _options.clockSide != ClockSide::Off && _lastSource == _options.clockSide)
        remaining = _clock.budget(now(), _turnStart);
    if (remaining == 0) return @"Auto Play stops when your clock reaches zero.";
    if (t.seconds == 0 || (remaining > 0 && remaining <= _options.hurrySeconds))
        return @"No extra wait. The engine still needs time to choose a move.";
    if (t.pace == Pace::Fixed) {
        if (t.jitter > 0)
            return [NSString stringWithFormat:@"After analysis, wait %@ to %@ when time allows.",
                    durationText(thinkTime(t, Difficulty::Normal, 0, 0)),
                    durationText(thinkTime(t, Difficulty::Normal, 1, 1))];
        return @"Wait this long after analysis when time allows.";
    }
    // Use the center of the timing distribution without drawing a move or
    // changing the scheduled deadline as the player drags the slider.
    auto estimate = [&](Difficulty level, double roll = 1.) {
        auto d = [self turnInfo];
        if (roll == 0) d.materialOffer = true;
        Deadline preview;
        preview.plan(0, 0, t, level, .5, .5, d, remaining, int(_options.hurrySeconds), roll);
        preview.constrain(0, 0, remaining, d, level, int(_options.hurrySeconds));
        return durationText(preview.wait(0));
    };
    if (_options.forcedOnly)
        return [NSString stringWithFormat:@"Only legal reply · about %@ including analysis.", estimate(Difficulty::Forced)];
    NSString *critical = estimate(Difficulty::Critical);
    NSString *extended = estimate(Difficulty::Critical, 0);
    NSString *detail = [critical isEqual:extended] ? @"Estimates include engine time." :
        [NSString stringWithFormat:@"Material at risk · occasional %@ incl. analysis", extended];
    return [NSString stringWithFormat:@"Routine %@  ·  Critical %@\n%@", estimate(Difficulty::Routine), critical, detail];
}

- (int)searchLimitMs {
    if (!_options.enabled || ![self eligible] || self.inOpening || _game.skipped) return 0;
    const double remaining = [self remaining];
    return playerSearchMs(remaining, [self turnInfo], int(_options.hurrySeconds), _options.pace, _options.typicalTime);
}

- (BOOL)playingBlack { return _game.player == 1; }
- (BOOL)draggingPiece { return _input.draggingPiece; }
- (BOOL)canPlayOnce { return _primary.length && !_input && [self eligible]; }
- (BOOL)canSkip { return _options.enabled && !_input && !self.inOpening && [self eligible]; }
- (BOOL)canTakeOver { return _options.enabled && self.inOpening && _board.window && _game.player >= 0; }
- (BOOL)skipped { return _game.skipped; }
- (BOOL)inOpening { return !_early && _game.manualOpening(int(_options.openingMoves)); }
- (BOOL)hidingHints { return _options.hideOpeningHints && self.canTakeOver; }
- (NSInteger)completed { return _game.completed; }

- (NSString *)status {
    if (!_board.window) return @"Waiting for a game";
    if (_game.player < 0) return _stopReason ?: @"Waiting for a game";
    if (_options.enabled && self.inOpening)
        return [NSString stringWithFormat:@"Your opening · %d of %ld moves played", _game.completed, (long)_options.openingMoves];
    if (!_game.ourTurn()) return @"Opponent’s turn";
    if (_stopReason.length) return _stopReason;
    if (_suspended || _needsFresh) return @"Waiting for a fresh position";
    if (_game.skipped) return @"Your turn · Auto Play skipped";
    if (_noMove) return @"No move available";
    if (!_primary.length) return @"Waiting for a suggestion";
    if (!_options.enabled) return @"Play one move without turning Auto Play on";
    if (_options.forcedOnly) {
        if (!_decision.legal) {
            std::string unused;
            chess::inspectMove(_fen.UTF8String, _primary.UTF8String, _decision, unused);
        }
        if (_decision.legal > 1) return @"Several legal moves · your choice";
    }
    if (_options.requireClock && _options.clockSide != ClockSide::Off && ([self remaining] < 0 || _clock.sample < 0))
        return @"Waiting for your clock";
    if (_bookStatus) return _bookStatus;
    return _menu ? @"Ready when you close settings" : @"Your turn";
}

- (void)stopInput {
    ++_generation;
    CHBoardInput *pending = _nativeInput;
    _nativeInput = nil;
    [pending cancel];
    if (!_premoves.empty()) {
        _premoves.clear();
        if (_preparedChanged) _preparedChanged();
    }
    _waiting = NO;
    _resumePlan = _resumeDrag = NO;
    _once = NO;
    CHBoardInput *active = _input;
    _input = nil;
    [active cancel];
    if (_countdown) _countdown(-1, 0);
}

- (void)invalidateSuggestion {
    [self stopInput];
    _premove = nil;
    _bookMove = _bookStatus = nil;
    _primary = _alternative = _planned = nil;
    _noMove = NO;
    _decision = {};
    _expected = {};
    _expectedFen.clear();
}

- (void)reset {
    [self invalidateSuggestion];
    [_reader reset];
    [_heldTouches removeAllObjects];
    _board = nil;
    _game = {};
    _native = {};
    _slot = book::Slot::Unknown;
    _clock = {};
    _gains = {};
    _beforeGesture = NoClock;
    _startingClock = NoClock;
    _spentHeavily = NO;
    _early = NO;
    _prefersDrag = NO;
    _fen = _stopReason = _lastMove = nil;
}

- (void)waitForBoardSync:(UIView *)board {
    if (_board == board && _game.player < 0 && _stopReason) return;
    [self reset];
    _board = board;
    _stopReason = @"Waiting for a move to confirm the turn";
}

- (BOOL)confirmsMove:(const Board&)b fen:(NSString *)fen {
    if (!_input.deliveredAt || !_planned) return NO;
    if (_expected.sameTurn(b)) return YES;
    // A bot can reply before the next board poll. Verify the extra ply from
    // the expected position instead of assuming any changed board is success.
    if (b.turn != _game.player || _expectedFen.empty()) return NO;
    std::string placement(fen.UTF8String);
    placement.resize(placement.find(' '));
    return !chess::nextPosition(_expectedFen.c_str(), placement.c_str()).empty();
}

- (void)startTurnAfterTakeback:(BOOL)takeback {
    if (!_game.ourTurn()) return;
    BOOL held = NO;
    for (UITouch *touch in _heldTouches) {
        if (touch.phase == UITouchPhaseBegan || touch.phase == UITouchPhaseMoved ||
            touch.phase == UITouchPhaseStationary) {
            held = YES;
            break;
        }
    }
    [_heldTouches removeAllObjects];
    if (!_options.enabled) return;
    if (self.inOpening) { [self remaining]; return; }
    if (takeback) { [self hold:@"Takeback · your turn"]; return; }
    if (held) { [self hold:@"You took over this turn"]; return; }
    // Sample before either engine starts. Maia can be loading just
    // as a timer disappears or switches to a new view.
    if (_lastSource == _options.clockSide && _options.clockSide != ClockSide::Off)
        _clock.previousLimit = _gains.shortLimit(_game.completed);
    [self remaining];
    _gains.nextTurn(_game.completed, _clock.visible ? _clock.sample : NoClock);
}

- (void)observe:(NSString *)fen board:(UIView *)board player:(NSInteger)player
        flipped:(BOOL)flipped fresh:(BOOL)fresh {
    if (!board.window || player < 0 || player > 1 || !fen.length) { [self reset]; return; }
    Board b;
    if (!readBoard(fen.UTF8String, b)) { [self invalidateSuggestion]; _fen = nil; return; }
    if (_board != board || player != _game.player) [self reset];
    if (fresh) ++_readings;
    if (_fen && ![_fen isEqualToString:fen] && _game.board.covers(b)) {
        b = _game.board;
        fen = _fen;
    }
    const BOOL orientationChanged = _board && _flipped != flipped;
    const BOOL counterUpdate = (_input || _waiting) && _game.ourTurn() &&
        _game.board.sameInputPosition(b, _game.completed + 1);
    const BOOL takeback = _game.board.hasCounters && b.hasCounters && b.ply() < _game.board.ply() && !b.initial();
    _board = board;
    _flipped = flipped;
    const BOOL wasOurTurn = _game.ourTurn();
    if (orientationChanged || takeback || b.initial()) _gains = {};
    if (_game.observe(b, int(player))) {
        if (orientationChanged || takeback || b.initial()) _native = {};
        const auto sentMove = _native.plan.move;
        bool confirmedNative = _native.advance(fen.UTF8String, now());
        if (confirmedNative) {
            _lastMove = [NSString stringWithFormat:@"%s · Premove confirmed", sentMove.c_str()];
            if (_trace) _trace(_lastMove);
        }
        if (!player) _slot = book::Slot::White;
        else if (b.initial()) _slot = book::Slot::Unknown;
        else if (b.turn == 1 && !_game.completed) _slot = book::firstMove(b);
        if (wasOurTurn || b.initial() || takeback) _spentHeavily = NO;
        if (b.initial()) {
            _startingClock = NoClock;
            _early = NO;
            _prefersDrag = NO;
            _lastMove = nil;
        } else if ([self confirmsMove:b fen:fen]) {
            if (!orientationChanged && !takeback)
                _gains.confirmed(_game.completed, _beforeGesture);
            if (_input.retried) _prefersDrag = YES;
            const double elapsed = _input.deliveredAt - _turnStart;
            _spentHeavily = _options.pace == Pace::Natural && _startingClock > 0 &&
                             elapsed >= std::max(10., .045 * _startingClock);
            NSString *reason = levelName(_level);
            if (_level == Difficulty::Routine && simpleReply(_decision)) {
                if (_decision.familiar) reason = @"Familiar opening";
                else if (_decision.recapture) reason = @"Recapture";
            }
            if (_level >= Difficulty::Complex) {
                if (_decision.choices.onlyDefense) reason = @"Tough defense";
                else if (_decision.riskyExchange) reason = @"Material at risk";
            }
            if (_deadline.extraFraction > 0 && elapsed >= 2. * _options.typicalTime)
                reason = [reason stringByAppendingString:@" · Long think"];
            if (_bookMove) reason = _bookStatus;
            if (_premove) reason = _decision.mateInOne ? @"Premove · Mate" :
                                    _decision.recapture ? @"Premove · Recapture" : @"Premove · Forced reply";
            _lastMove = [NSString stringWithFormat:@"%@ · %.1f s · %@%@%@", _planned, _input.deliveredAt - _turnStart,
                         reason, _deadline.limited ? @" · Clock limited" : @"",
                         _input.retried ? @" · Drag retry" : @""];
            if (_trace) _trace([@"confirmed " stringByAppendingString:_lastMove]);
        } else if (wasOurTurn) _gains = {}; // Manual move or unconfirmed transition.
        // Consume one opponent turn. Never carry a plan across a rotation,
        // correction, takeback or an unverified jump in the game history.
        NSString *match = nil;
        if (!wasOurTurn && _game.ourTurn() && fresh && !orientationChanged && !takeback &&
            !_menu && [self premovesEnabled]) {
            for (const auto& plan : _premoves)
                if (plan.matches(fen.UTF8String) && (!_options.forcedOnly || plan.onlyReply)) {
                    match = @(plan.move.c_str());
                    break;
                }
        }
        if (!confirmedNative && !_premoves.empty() && _trace)
            _trace(match ? [@"Premove matched " stringByAppendingString:match] : @"Premove discarded · turn did not match");
        [self invalidateSuggestion];
        _clock = {};
        _stopReason = nil;
        _turnStart = now();
        if (takeback) _lastMove = nil;
        [self startTurnAfterTakeback:takeback];
        if (!_game.skipped) _premove = match;
    } else if (orientationChanged) {
        [self hold:@"Board rotated · your turn"];
    } else if (![_fen isEqualToString:fen] && !counterUpdate) {
        // A FEN correction can change en passant, castling rights or the
        // opening count while all pieces stay put. Preserve a manual skip.
        if (_input) [self hold:@"Position updated · your turn"];
        [self invalidateSuggestion];
    } else if (fresh && _input) {
        [_input observeUnchanged];
    }
    _fen = [fen copy];
    if (fresh && _needsFresh && !_suspended && now() >= _resumeAfter) {
        if (!_game.ourTurn()) {
            _needsFresh = NO;
            // Re-arm even if this is a repeated poll of the same position.
            NSUInteger generation = _generation, request = _planRequest;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (generation == self->_generation && request == self->_planRequest) [self preparePremoves];
            });
            return;
        }
        // The observer can run inside refreshPosition. Finish updating the
        // host's current FEN before validating or starting another gesture.
        NSUInteger generation = _generation;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self->_generation || !self->_needsFresh || ![self eligible]) return;
            self->_needsFresh = NO;
            [self schedule];
        });
    }
}

- (BOOL)premovesEnabled {
    return _options.enabled && _options.safePremoves && _options.pace == Pace::Natural &&
           !_suspended && !_needsFresh && _board.window && !self.inOpening;
}

- (BOOL)hasPreparedPremoves { return !_premoves.empty() && !_menu && [self premovesEnabled]; }

- (NSString *)preparedText {
    if (!self.hasPreparedPremoves) return nil;
    if (_native.sent) return [NSString stringWithFormat:@"Sent %s", _native.plan.label.c_str()];
    if (_nativeInput) return [NSString stringWithFormat:@"Sending %s", _native.plan.label.c_str()];
    return [NSString stringWithFormat:@"Plan %s", _premoves.front().label.c_str()];
}

- (BOOL)canSubmitPremove {
    return !_menu && [self premovesEnabled] && !_game.ourTurn() && !_heldTouches.count &&
           UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
           _validPremoveBoard && _validPremoveBoard(_board, _game.player, _flipped, _fen);
}

- (void)submitPremove {
    if (_native.attempted || ![self canSubmitPremove]) return;
    const auto *opening = CHOpening(_options.repertoire, _slot);
    for (const auto& candidate : _premoves) {
        if (candidate.nativeResult.empty()) continue;
        if (opening && _game.completed < 10) {
            const auto *reply = book::lookup(*opening, candidate.position);
            if (reply && candidate.move != reply->uci) continue;
        }
        if (_options.clockSide != ClockSide::Off) {
            double seconds = [self clockValue];
            if (seconds == 0 || (_options.requireClock && seconds < 0)) return;
        }
        if (_native.begin(candidate)) break;
    }
    if (!_native.attempted) return;
    NSUInteger generation = _generation;
    if ((_refreshPosition && !_refreshPosition()) || generation != _generation || ![self canSubmitPremove]) return;

    // A continuous drag can land on our own occupied square without a
    // separate selection. Honor a user who explicitly chose two taps.
    Input mode = _options.input == Input::Tap ? Input::Tap : Input::Drag;
    CHBoardInput *input = [[CHBoardInput alloc] initWithBoard:_board move:@(_native.plan.move.c_str())
                                                    flipped:_flipped input:mode];
    if (!input) return;
    __weak CHAutoPlayer *weakSelf = self;
    input.timing = QuickGesture;
    input.refreshPosition = _refreshPosition;
    input.canContinue = ^BOOL{
        CHAutoPlayer *owner = weakSelf;
        return owner && generation == owner->_generation && [owner canSubmitPremove];
    };
    input.premoveSent = ^{
        CHAutoPlayer *owner = weakSelf;
        if (!owner || generation != owner->_generation) return;
        owner->_nativeInput = nil;
        owner->_native.sent = true;
        if (owner.trace) owner.trace([NSString stringWithFormat:@"Premove sent %s", owner->_native.plan.move.c_str()]);
        if (owner.preparedChanged) owner.preparedChanged();
    };
    input.finished = ^(CHGestureResult result) {
        CHAutoPlayer *owner = weakSelf;
        if (!owner || generation != owner->_generation) return;
        owner->_nativeInput = nil;
        if (owner.trace) owner.trace([NSString stringWithFormat:@"Premove gesture stopped (%ld) · local only", (long)result]);
        if (owner.preparedChanged) owner.preparedChanged();
    };
    _nativeInput = input;
    [input start];
}

- (void)preparePremoves {
    if (![self premovesEnabled] || _menu || _game.ourTurn() || !_fen.length || _game.player < 0) return;
    NSUInteger generation = _generation, request = ++_planRequest;
    EnginePreparePremoves(_fen.UTF8String, ^(const chess::Premoves& plans, NSString *reason) {
        if (generation != self->_generation || request != self->_planRequest || ![self premovesEnabled]) return;
        if (self.trace) self.trace([@"Premove · " stringByAppendingString:reason]);
        self->_premoves.clear();
        for (const auto& plan : plans)
            if (!self.options.forcedOnly || plan.onlyReply) self->_premoves.push_back(plan);
        if (!self->_premoves.empty()) [self submitPremove];
        if (self.preparedChanged) self.preparedChanged();
    });
}

- (BOOL)offerPremove:(NSString *)fen board:(UIView *)board {
    if (!_premove || _bookMove || _board != board || ![_fen isEqualToString:fen]) return NO;
    if (![self premovesEnabled] || _menu || _game.skipped || !_game.ourTurn() || ![self eligible]) {
        _premove = nil;
        return NO;
    }
    [self offer:_premove alternative:nil fen:fen board:board choices:Choices{0}];
    return YES;
}

- (BOOL)offerOpening:(NSString *)fen board:(UIView *)board {
    if (!_options.enabled || self.inOpening || !_game.ourTurn() || _input ||
        _board != board || ![_fen isEqualToString:fen] || _game.completed >= 10) return NO;
    auto opening = CHOpening(_options.repertoire, _slot);
    if (!opening) return NO;
    auto reply = book::lookup(*opening, fen.UTF8String);
    Decision decision{};
    std::string after;
    if (!reply || !chess::inspectMove(fen.UTF8String, reply->uci, decision, after)) {
        _bookStatus = @"Out of book · Engine move";
        return NO;
    }
    _bookMove = @(reply->uci);
    _bookStatus = [NSString stringWithFormat:@"%@ · %@", @(opening->name), @(reply->san)];
    [self offer:_bookMove alternative:nil fen:fen board:board choices:Choices{0}];
    return YES;
}

- (BOOL)tryOpeningPlan:(NSString *)fen board:(UIView *)board completion:(void (^)(BOOL))completion {
    if (!_options.enabled || !_options.adaptOpenings || _options.forcedOnly || self.inOpening || _game.skipped ||
        !_game.ourTurn() || _game.completed >= 10 || _input || _premove || _bookMove ||
        _board != board || ![_fen isEqualToString:fen]) return NO;
    auto opening = CHOpening(_options.repertoire, _slot);
    if (!opening) return NO;
    const double left = [self remaining];
    if (left >= 0 && left <= _options.hurrySeconds + 2) return NO;
    const auto goals = book::candidates(*opening, _game.board);
    if (goals.empty()) return NO;
    const int millis = left >= 0 && left < 25 ? 45 : 90;
    EngineCheckOpening(fen.UTF8String, goals, millis, ^(NSString *move) {
        // The user can change the repertoire, skip a move, or move manually
        // while the worker is comparing candidates.
        if (self->_board != board || ![self->_fen isEqualToString:fen] || !self->_game.ourTurn()) return;
        if (!move || !self.options.enabled || !self.options.adaptOpenings || self.options.forcedOnly || self.inOpening ||
            self->_game.skipped || self->_input || self->_premove || self->_bookMove ||
            CHOpening(self.options.repertoire, self->_slot) != opening) {
            completion(NO);
            return;
        }
        self->_bookMove = move;
        self->_bookStatus = [NSString stringWithFormat:@"%@ · Setup", @(opening->name)];
        [self offer:move alternative:nil fen:fen board:board choices:Choices{0}];
        completion(YES);
    });
    return YES;
}

- (void)offer:(NSString *)move alternative:(NSString *)alt fen:(NSString *)fen
        board:(UIView *)board choices:(Choices)choices {
    if (board != _board || ![_fen isEqualToString:fen] || !_game.ourTurn() || _input) return;
    if (_bookMove && ![_bookMove isEqualToString:move]) return;
    if (_premove && _primary && ![_premove isEqualToString:move]) return;
    if (![_premove isEqualToString:move] || ![self premovesEnabled]) _premove = nil;
    if (!move.length) { [self noSuggestion]; return; }
    _primary = [move copy];
    _alternative = _bookMove ? nil : [alt copy];
    _choices = choices;
    _noMove = NO;
    if (!_waiting) [self schedule];
}

- (void)noSuggestion {
    [self invalidateSuggestion];
    _noMove = YES;
}

- (void)hold:(NSString *)reason {
    [self stopInput];
    _game.skipped = true;
    _stopReason = [reason copy];
    if (_trace) _trace(reason);
}

- (void)menuOpened {
    _menu = YES;
    if (_input) [self hold:@"Interrupted · your turn"];
    else [self stopInput];
}

- (void)menuClosed {
    if (!_menu) return;
    _menu = NO;
    if (!_game.ourTurn()) [self preparePremoves];
    [self schedule];
}

- (void)requestOnce {
    if (!self.canPlayOnce) return;
    _once = YES;
    if (!_menu) [self schedule];
}

- (void)toggleSkip {
    if (!self.canSkip) return;
    if (_game.skipped) {
        _game.skipped = false;
        _stopReason = nil;
        [self schedule];
    } else [self hold:@"Your turn · Auto Play skipped"];
}

- (void)takeOver {
    if (!self.canTakeOver) return;
    _early = YES;
    _game.skipped = false;
    _stopReason = nil;
    [self schedule];
}

- (void)openingChanged {
    // Changing the requested opening explicitly re-arms a previous early
    // takeover. Do not clear any turn the player took over by touching.
    _early = NO;
    if (self.inOpening) [self stopInput];
    else [self schedule];
}

// A manual drag can start while the opponent is moving. Only yield the new
// turn if a finger is still down when it starts. A completed touch on the
// opponent's turn must not skip the next automatic reply.
- (void)trackContact:(UITouch *)touch {
    if (touch.phase == UITouchPhaseEnded || touch.phase == UITouchPhaseCancelled) {
        [_heldTouches removeObject:touch];
    } else if (touch.phase == UITouchPhaseBegan) {
        if (_game.ourTurn()) [self manualTouch:touch.view];
        else if (_options.enabled && _board && [touch.view isDescendantOfView:_board]) {
            // A real board touch disarms speculative replies, even if the
            // finger lifts in time for normal play on the next turn.
            [self stopInput];
            _native = {};
            _native.attempted = true; // never queue over a manual premove
            if (!_heldTouches) _heldTouches = [NSHashTable weakObjectsHashTable];
            [_heldTouches addObject:touch];
        }
    }
}

- (void)manualTouch:(UIView *)view {
    if (!(_options.enabled || _once || _input) || !_game.ourTurn() || (_game.skipped && !_once) || !_board) return;
    if ([view isDescendantOfView:_board]) [self hold:@"You took over this turn"];
}

- (void)updateIdleTimer:(BOOL)assistantEnabled {
    UIApplication *app = UIApplication.sharedApplication;
    BOOL keepAwake = assistantEnabled && _options.enabled && !_suspended &&
                     app.applicationState == UIApplicationStateActive;
    if (keepAwake && !app.idleTimerDisabled) {
        app.idleTimerDisabled = YES;
        _ownsIdleTimer = YES;
    } else if (!keepAwake && _ownsIdleTimer) {
        app.idleTimerDisabled = NO;
        _ownsIdleTimer = NO;
    }
}

- (void)resignActive {
    if (_suspended) return;
    _suspended = YES;
    [self updateIdleTimer:NO];
    [_heldTouches removeAllObjects];
    // Drop every in-flight touch. Keep only the plan and its original
    // deadline, so elapsed thinking time still counts on return.
    BOOL resume = _options.enabled && !_once && !_game.skipped && (_waiting || _input || _resumePlan);
    BOOL drag = _input || _resumeDrag;
    [self stopInput];
    _resumePlan = resume;
    _resumeDrag = resume && drag;
}

- (void)becomeActive {
    if (!_suspended) return;
    _suspended = NO;
    _needsFresh = _options.enabled && !_game.skipped;
    // Let pending server updates arrive before retrying a partial gesture.
    _resumeAfter = now() + (_resumeDrag ? .85 : .15);
    [_reader reset];
}

- (void)schedule {
    if (_needsFresh || _menu || _waiting || _input || !_primary || _suspended || !_game.ourTurn()) return;
    if (!_once && (!_options.enabled || self.inOpening || _game.skipped)) return;
    if (!_board.window) {
        // A suggestion can finish in the middle of a UIKit reparent. A
        // repeated observation used to return without scheduling it again.
        if (!_once) _needsFresh = YES;
        return;
    }
    BOOL resume = _resumePlan && !_once && _planned.length;
    NSString *chosen = resume ? _planned : _primary;
    if (!resume && !_once && !_premove && _options.alternateEnabled && _alternative.length &&
        arc4random_uniform(100) < _options.alternatePercent) chosen = _alternative;

    Decision d = [self turnInfo];
    std::string after;
    if (!chess::inspectMove(_fen.UTF8String, chosen.UTF8String, d, after) ||
        !readBoard(after, _expected)) {
        [self hold:@"Suggestion no longer legal"];
        return;
    }
    d.moveNumber = _game.completed + 1;
    d.choices = _choices;
    if (_bookMove && !d.inCheck && !d.givesCheck && !d.capture && !d.promotion && !d.riskyExchange)
        d.familiar = true;
    d.recapture = d.capture && _game.lastCapture == square([chosen characterAtIndex:2], [chosen characterAtIndex:3]);
    _decision = d;
    if (!_once && _options.forcedOnly && d.legal != 1) return;
    _level = difficulty(d);
    _planned = chosen;
    _expectedFen = std::move(after);
    _stopReason = nil;
    Timing t = [self timing];
    const double ready = now();
    if (_once || _premove) _deadline.start(_turnStart, ready, t.pace, 0);
    else if (!resume) _deadline.plan(_turnStart, ready, t, _level, quantile(), quantile(),
                        d, [self remaining], int(_options.hurrySeconds), quantile());
    _countdownStart = ready;
    _waitForStableBoard = 0;
    _retryLayout = NO;
    _turnWindow = _board.window;
    _frameCheck = {};
    if (CHBoardWindowReady(_turnWindow)) _frameCheck.observe(CHBoardFrame(_board), ready);
    _waiting = YES;
    ++_generation;
    [self tick];
}

- (void)tickAfter:(double)interval {
    NSUInteger generation = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, int64_t(interval * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation == _generation) [self tick];
    });
}

- (void)waitForLayout {
    if (!_waitForStableBoard) _waitForStableBoard = now() + 1.25;
    if (now() >= _waitForStableBoard) {
        [self hold:@"Board not ready · your turn"];
        return;
    }
    [self tickAfter:.055];
}

- (void)tick {
    if (!_waiting) return;
    if (_menu || _suspended || !(_options.enabled || _once) || !_turnWindow ||
        (_board.window && _turnWindow != _board.window)) { [self stopInput]; return; }
    if (![self eligible] || !CHBoardWindowReady(_turnWindow)) {
        _frameCheck = {};
        [self waitForLayout];
        return;
    }
    double remaining = [self remaining];
    double time = now();
    if (remaining == 0) { [self hold:@"Clock expired"]; return; }
    if (_clock.sample < 0 && !_once && _options.requireClock && _options.clockSide != ClockSide::Off) {
        _waitForStableBoard = 0;
        [self tickAfter:time - _countdownStart < 3 ? 0.4 : 1.0];
        return;
    }
    if (_options.pace == Pace::Natural && _decision.startingClock <= 0 && _startingClock > 0)
        _decision.startingClock = _startingClock;
    _deadline.constrain(_turnStart, time, remaining, _decision, _level, int(_options.hurrySeconds));
    const double wait = _deadline.wait(time);
    // Give the host time to consume a sent gesture. beginInput polls the
    // actual board again before allowing a fallback if the queue was off.
    if (_native.fallbackAt > time) {
        [self tickAfter:_native.fallbackAt - time];
        return;
    }
    if (wait <= 0.005) { [self beginInput]; return; }
    _waitForStableBoard = 0; // the planned delay is not a layout failure
    if (_countdown && _options.showCountdown && _deadline.due - _countdownStart >= 0.5)
        _countdown(wait / (_deadline.due - _countdownStart), NSInteger(ceil(wait)));
    [self tickAfter:std::min(wait, wait > 20 ? 0.5 : wait > 5 ? 0.25 : 0.1)];
}

- (void)beginInput {
    NSUInteger generation = _generation;
    BOOL stable = !_refreshPosition || _refreshPosition();
    if (!_waiting || generation != _generation) return;
    if (_menu || (_board.window && _turnWindow != _board.window)) { [self stopInput]; return; }
    double remaining = [self remaining];
    if (remaining == 0) { [self hold:@"Clock expired"]; return; }
    if (!stable || ![self eligible] || !CHBoardWindowReady(_turnWindow) ||
        (_retryLayout && _readings == _retryAtReading)) {
        _frameCheck = {};
        [self waitForLayout];
        return;
    }
    // At startup wait for the player rows and squares to stop moving. After
    // a relayout also require an independent reading of this same position.
    const auto frame = CHBoardFrame(_board);
    if ((_game.completed < 2 || _retryLayout || !_frameCheck.anchor.aligned(frame)) &&
        !_frameCheck.observe(frame, now())) {
        [self waitForLayout];
        return;
    }
    _waiting = NO;
    if (_native.fallbackAt) {
        if (_trace) _trace(@"No board change after sent premove · fallback");
        _native = {};
    }
    if (_countdown) _countdown(-1, 0);
    Input mode = _options.input;
    if (mode == Input::Automatic && (_prefersDrag || _resumeDrag)) mode = Input::Drag;
    _resumePlan = _resumeDrag = NO;
    CHBoardInput *input = [[CHBoardInput alloc] initWithBoard:_board move:_planned flipped:_flipped input:mode];
    if (!input) { [self hold:@"Board unavailable"]; return; }
    _beforeGesture = _clock.visible && now() - _clock.sampledAt < 1.5 ? _clock.sample : NoClock;
    input.timing = _premove ? QuickGesture : gestureTiming(remaining);
    __weak CHAutoPlayer *weakSelf = self;
    input.canContinue = ^BOOL{
        CHAutoPlayer *owner = weakSelf;
        if (!owner || generation != owner->_generation || owner->_menu ||
            !(owner.options.enabled || owner->_once) || ![owner eligible]) return NO;
        if ([owner remaining] == 0) { [owner hold:@"Clock expired"]; return NO; }
        return YES;
    };
    input.refreshPosition = _refreshPosition;
    input.awaitingBoard = _awaitingBoard;
    input.finished = ^(CHGestureResult result) {
        CHAutoPlayer *owner = weakSelf;
        if (!owner || generation != owner->_generation) return;
        NSString *reason;
        switch (result) {
            case CHGestureLayout:
                // Nothing reached the destination. Only Automatic may try a
                // single drag on the same board after a fresh position check.
                if (!owner->_retryLayout && !owner->_input.deliveredAt && !owner->_once &&
                    !owner->_premove && owner.options.enabled && owner.options.input == Input::Automatic &&
                    owner->_turnWindow && owner->_board.window == owner->_turnWindow && [owner eligible]) {
                    owner->_input = nil;
                    owner->_retryLayout = YES;
                    owner->_retryAtReading = owner->_readings;
                    owner->_frameCheck = {};
                    owner->_waitForStableBoard = 0;
                    owner->_waiting = owner->_resumeDrag = YES;
                    if (owner.trace) owner.trace(@"Layout shifted · verifying the same position before retry");
                    [owner tickAfter:.06];
                    return;
                }
                reason = @"Board moved · your turn";
                break;
            case CHGestureStopped: reason = @"Board unavailable · your turn"; break;
            case CHGestureCovered: reason = @"Board covered"; break;
            case CHGestureFailed: reason = @"Touch interrupted"; break;
            case CHGestureUnconfirmed:
                if (owner.options.input == Input::Automatic) owner->_prefersDrag = NO;
                reason = @"Move unconfirmed";
                break;
            case CHGesturePromotion: {
                NSString *piece = @{@"q":@"queen", @"r":@"rook", @"b":@"bishop", @"n":@"knight"}
                    [[owner->_planned substringFromIndex:4]];
                reason = [@"Choose " stringByAppendingString:piece];
                break;
            }
        }
        [owner hold:reason];
        if (owner.notice) owner.notice(reason);
    };
    _input = input;
    if (_trace) _trace([NSString stringWithFormat:@"%@ after %.2fs · %@%@", _planned, now() - _turnStart,
                        levelName(_level), _deadline.limited ? @" · clock limited" : @""]);
    [input start];
}
@end
