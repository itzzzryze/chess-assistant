#import "AutoPlayer.h"
#import "BoardInput.h"
#import "PlayerClock.h"
#include "Position.h"
#include "../StockfishBridge.h"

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
} // namespace

@implementation CHAutoPlayer {
    __weak UIView *_board;
    BOOL _flipped;
    NSString *_fen;
    Game _game;
    CHPlayerClock *_reader;
    TurnClock _clock;
    ClockSide _lastSource;
    NSString *_primary, *_alternative;
    double _ambiguity;
    int _changes;
    BOOL _menu, _once, _early, _waiting, _noMove, _sent;
    double _turnStart, _countdownStart;
    Deadline _deadline;
    Decision _decision;
    Difficulty _level;
    NSUInteger _generation;
    NSString *_planned;
    Board _expected;
    CHBoardInput *_input;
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
    return board.window && _game.ourTurn() && _validBoard &&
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
    if (value < 0) return @"Clock unavailable · using your pace";
    return [NSString stringWithFormat:@"Your clock  %@  ·  %@", displayClock(value), _reader.below ? @"Below" : @"Above"];
}

- (double)remaining {
    if (_lastSource != _options.clockSide) {
        _lastSource = _options.clockSide;
        _clock = {};
    }
    if (_options.clockSide == ClockSide::Off) return NoClock;
    return _clock.update(now(), [self clockValue]);
}

- (int)searchLimitMs {
    if (!_options.enabled || ![self eligible] || self.inOpening || _game.skipped) return 0;
    Decision d;
    d.moveNumber = _game.completed + 1;
    d.pieces = _game.board.pieces;
    return autoplay::searchLimitMs([self remaining], d, int(_options.hurrySeconds));
}

- (BOOL)canPlayOnce { return _primary.length && !_input && [self eligible]; }
- (BOOL)canSkip { return _options.enabled && !_input && !self.inOpening && [self eligible]; }
- (BOOL)canTakeOver { return _options.enabled && self.inOpening && _board.window && _game.player >= 0; }
- (BOOL)skipped { return _game.skipped; }
- (BOOL)inOpening { return !_early && _game.manualOpening(int(_options.openingMoves)); }
- (NSInteger)completed { return _game.completed; }

- (NSString *)status {
    if (!_board.window || _game.player < 0) return @"Waiting for a game";
    if (_options.enabled && self.inOpening)
        return [NSString stringWithFormat:@"Your opening · %d of %ld moves played", _game.completed, (long)_options.openingMoves];
    if (!_game.ourTurn()) return @"Opponent’s turn";
    if (_stopReason.length) return _stopReason;
    if (_game.skipped) return @"Your turn · Auto Play skipped";
    if (_noMove) return @"No move available";
    if (!_primary.length) return @"Waiting for a suggestion";
    if (!_options.enabled) return @"Play one move without turning Auto Play on";
    if (_options.forcedOnly && _decision.legal > 1) return @"Several legal moves · your choice";
    return _menu ? @"Ready when you close settings" : @"Your turn";
}

- (void)stopInput {
    ++_generation;
    _waiting = NO;
    _once = NO;
    CHBoardInput *active = _input;
    _input = nil;
    [active cancel];
    if (_countdown) _countdown(-1, 0);
}

- (void)invalidateSuggestion {
    [self stopInput];
    _primary = _alternative = _planned = nil;
    _noMove = NO;
    _sent = NO;
    _decision = {};
    _expected = {};
}

- (void)reset {
    [self invalidateSuggestion];
    [_reader reset];
    _board = nil;
    _game = {};
    _clock = {};
    _early = NO;
    _fen = _stopReason = _lastMove = nil;
}

- (void)observe:(NSString *)fen board:(UIView *)board player:(NSInteger)player
        flipped:(BOOL)flipped fresh:(BOOL)fresh {
    if (!board.window || player < 0 || player > 1 || !fen.length) { [self reset]; return; }
    Board b;
    if (!readBoard(fen.UTF8String, b)) { [self invalidateSuggestion]; return; }
    if (_board != board || player != _game.player) [self reset];
    const BOOL orientationChanged = _board && _flipped != flipped;
    _board = board;
    _flipped = flipped;
    if (_game.observe(b, int(player))) {
        if (b.initial()) {
            _early = NO;
            _lastMove = nil;
        } else if (_sent && _planned && _expected.sameTurn(b)) {
            _lastMove = [NSString stringWithFormat:@"%@ · %.1fs · %@%@", _planned, now() - _turnStart,
                         levelName(_level), _input.retried ? @" · Drag retry" : @""];
            if (_trace) _trace([@"confirmed " stringByAppendingString:_lastMove]);
        }
        [self invalidateSuggestion];
        _clock = {};
        _stopReason = nil;
        _turnStart = now();
    } else if (orientationChanged) {
        [self hold:@"Board rotated · your turn"];
    } else if (fresh && _input) {
        [_input observeUnchanged];
    }
    _fen = [fen copy];
}

- (void)offer:(NSString *)move alternative:(NSString *)alt fen:(NSString *)fen
        board:(UIView *)board ambiguity:(double)ambiguity changes:(int)changes {
    if (board != _board || ![_fen isEqualToString:fen] || !_game.ourTurn() || _input) return;
    if (!move.length) { [self noSuggestion]; return; }
    _primary = [move copy];
    _alternative = [alt copy];
    _ambiguity = ambiguity;
    _changes = changes;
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

- (void)manualTouch:(UIView *)view {
    if (!(_options.enabled || _once || _input) || !_game.ourTurn() || (_game.skipped && !_once) || !_board) return;
    if ([view isDescendantOfView:_board]) {
        _sent = NO;
        [self hold:@"You took over this turn"];
    }
}

- (void)resignActive {
    if ((_options.enabled || _once || _input) && _game.ourTurn()) [self hold:@"App interrupted · your turn"];
    else [self stopInput];
}

- (void)schedule {
    if (_menu || _waiting || _input || !_primary || ![self eligible]) return;
    if (!_once && (!_options.enabled || self.inOpening || _game.skipped)) return;
    NSString *chosen = _primary;
    if (!_once && _options.alternateEnabled && _alternative.length &&
        arc4random_uniform(100) < _options.alternatePercent) chosen = _alternative;

    Decision d;
    std::string after;
    if (!chess::inspectMove(_fen.UTF8String, chosen.UTF8String, d, after) ||
        !readBoard(after, _expected)) {
        [self hold:@"Suggestion no longer legal"];
        return;
    }
    d.moveNumber = _game.completed + 1;
    d.ambiguity = _ambiguity;
    d.changes = _changes;
    d.recapture = d.capture && _game.lastCapture == square([chosen characterAtIndex:2], [chosen characterAtIndex:3]);
    _decision = d;
    if (!_once && _options.forcedOnly && d.legal != 1) return;
    _level = difficulty(d);
    _planned = chosen;
    _stopReason = nil;
    Timing t{_options.pace, _options.pace == Pace::Natural ? _options.typicalTime : _options.fixedDelay,
             _options.jitterEnabled ? _options.jitter : 0};
    const double ready = now();
    if (_once) _deadline.start(_turnStart, ready, t.pace, 0);
    else _deadline.plan(_turnStart, ready, t, _level, quantile(), quantile());
    _countdownStart = ready;
    _waiting = YES;
    ++_generation;
    [self tick];
}

- (void)tick {
    if (!_waiting) return;
    if (_menu || !(_options.enabled || _once) || ![self eligible]) { [self stopInput]; return; }
    double remaining = [self remaining];
    double time = now();
    if (remaining == 0) { [self hold:@"Clock expired"]; return; }
    _deadline.constrain(_turnStart, time, remaining, _decision, _level, int(_options.hurrySeconds));
    const double wait = _deadline.wait(time);
    if (wait <= 0.005) { [self beginInput]; return; }
    if (_countdown && _options.showCountdown && _deadline.due - _countdownStart >= 0.5)
        _countdown(wait / (_deadline.due - _countdownStart), NSInteger(ceil(wait)));
    NSUInteger generation = _generation;
    double interval = std::min(wait, wait > 20 ? 0.5 : wait > 5 ? 0.25 : 0.1);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, int64_t(interval * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation == _generation) [self tick];
    });
}

- (void)beginInput {
    _waiting = NO;
    if (_countdown) _countdown(-1, 0);
    CHBoardInput *input = [[CHBoardInput alloc] initWithBoard:_board move:_planned flipped:_flipped input:_options.input];
    if (!input) { [self hold:@"Board unavailable"]; return; }
    input.timing = gestureTiming([self remaining]);
    __weak CHAutoPlayer *weakSelf = self;
    NSUInteger generation = _generation;
    input.canContinue = ^BOOL{
        CHAutoPlayer *owner = weakSelf;
        return owner && generation == owner->_generation && !owner->_menu &&
               (owner.options.enabled || owner->_once) && [owner eligible];
    };
    input.awaitingBoard = _awaitingBoard;
    input.finished = ^(CHGestureResult result) {
        CHAutoPlayer *owner = weakSelf;
        if (!owner || generation != owner->_generation) return;
        NSString *reason;
        switch (result) {
            case CHGestureStopped: reason = @"Board changed · move stopped"; break;
            case CHGestureCovered: reason = @"Board covered"; break;
            case CHGestureFailed: reason = @"Touch interrupted"; break;
            case CHGestureUnconfirmed: reason = @"Move unconfirmed"; break;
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
    _sent = YES;
    if (_trace) _trace([NSString stringWithFormat:@"%@ after %.2fs · %@%@", _planned, now() - _turnStart,
                        levelName(_level), _deadline.limited ? @" · clock limited" : @""]);
    [input start];
}
@end
