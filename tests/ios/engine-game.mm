#import <UIKit/UIKit.h>
#import "AutoPlay/AutoPlayer.h"
#import "engine.h"
#import "maia.h"
#include "AutoPlay/Position.h"
#include <set>

// A real on-device round trip, independent of any chess service. Decode the
// physical coordinates delivered to this view and accept only legal moves.
@interface EngineBoard : UIView
@property(nonatomic, strong) CHAutoPlayer *player;
@property(nonatomic, strong) UILabel *clockLabel;
@property(nonatomic, copy) void (^completion)(NSString *error);
@property(nonatomic, copy) NSString *position;
@property(nonatomic, copy) NSString *expected;
@property(nonatomic) BOOL black;
@property(nonatomic) int selected;
@property(nonatomic) int releases;
@property(nonatomic) int moved;
@property(nonatomic) int moveNumber;
@property(nonatomic) int premoveCase;
@property(nonatomic, copy) NSString *queued;
- (void)start;
@end

namespace {
NSString *const firstPosition = @"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

NSString *apply(NSString *position, NSString *move) {
    autoplay::Decision info;
    std::string after;
    if (!chess::inspectMove(position.UTF8String, move.UTF8String, info, after)) return nil;
    return @(after.c_str());
}

bool validPolicy(NSString *fen, const MaiaResult& result) {
    if (!result.ok || result.count < 3 || result.count > 4 || !std::isfinite(result.whiteEval)) return false;
    double sum = 0;
    std::set<std::string> moves;
    for (int i = 0; i < result.count; ++i) {
        if (!apply(fen, @(result.moves[i])) || !moves.insert(result.moves[i]).second) return false;
        if (!std::isfinite(result.policy[i]) || result.policy[i] < 0 ||
            (i && result.policy[i] > result.policy[i-1])) return false;
        sum += result.policy[i];
    }
    return sum > 0 && sum <= 1.00001 && [@(result.move) isEqualToString:@(result.moves[0])];
}
} // namespace

@implementation EngineBoard
- (void)finish:(NSString *)error {
    if (!_completion) return;
    void (^done)(NSString *) = _completion;
    _completion = nil;
    EngineCancel();
    [_player reset];
    [self removeFromSuperview];
    done(error);
}

- (void)start {
    // Invalidate a queued score before UIKit has a chance to receive it.
    EnginePositionScore(firstPosition.UTF8String, ^(chess::PositionScore) {
        [self finish:@"A cancelled evaluation reached the board"];
    });
    EngineCancel();
    EnginePositionScore("r6k/1p3Qpp/pqp5/8/3Pp3/8/PP4PP/5RK1 w - - 6 26", ^(chess::PositionScore score) {
        if (!NSThread.isMainThread || score.whiteMate != 2) {
            [self finish:@"Expected Stockfish M2 on the main queue"];
            return;
        }
        EngineCancel();
        [self startGame];
    });
}

- (void)startGame {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            bool loaded = MaiaLoadEmbedded() && MaiaAvailable();
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!loaded) { [self finish:@"Core ML could not load the embedded Maia model"]; return; }
                // Warm NNUE outside the measured clock-drop test.
                EngineGo(firstPosition.UTF8String, 8, 3500, 3, ^(const EngineLine *lines, int count) {
                    bool ok = count == 3 && lines[0].hasScore;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (!ok) { [self finish:@"Stockfish warm-up returned no lines"]; return; }
                        NSString *after = apply(firstPosition, @"d2d4");
                        double began = NSProcessInfo.processInfo.systemUptime;
                        EngineGradePreview(after.UTF8String, firstPosition.UTF8String, ^(chess::Lines before, chess::Lines next) {
                            bool scored = before.count && next.count && before.lines[0].hasScore && next.lines[0].hasScore;
                            NSLog(@"Two-position grading preview %.1f ms", (NSProcessInfo.processInfo.systemUptime - began) * 1000.);
                            dispatch_async(dispatch_get_main_queue(), ^{
                                if (!scored) { [self finish:@"Missing move grade scores"]; return; }
                                [self checkPremove:1];
                            });
                        });
                    });
                });
            });
        }
    });
}

- (void)observe:(NSString *)position {
    _position = [position copy];
    [_player observe:position board:self player:_black flipped:_black fresh:YES];
}

- (void)configureSide:(BOOL)black {
    [_player reset];
    _black = black;
    _moveNumber = 6;
    _selected = -1;
    _releases = _moved = 0;
    _clockLabel.text = @"10:00";
    _player = [CHAutoPlayer new];
    CHAutoOptions *o = _player.options;
    o.enabled = YES;
    o.pace = autoplay::Pace::Natural;
    o.typicalTime = black ? .2 : 120;
    o.openingMoves = 5;
    o.hideOpeningHints = YES;
    o.forcedOnly = o.alternateEnabled = NO;
    o.hurrySeconds = 5;
    o.requireClock = YES;
    o.clockSide = autoplay::ClockSide::Auto;
    o.input = black ? autoplay::Input::Drag : autoplay::Input::Automatic;
    __weak EngineBoard *weakSelf = self;
    _player.validBoard = ^BOOL(UIView *board, NSInteger player, BOOL flip, NSString *fen) {
        EngineBoard *b = weakSelf;
        return b && board == b && player == b.black && flip == b.black && [fen isEqualToString:b.position];
    };
    _player.validPremoveBoard = _player.validBoard;
    _player.notice = ^(NSString *message) { [weakSelf finish:message]; };
}

// Use real board events, then model acceptance, a declined capture and
// an app that ignores the premove because the host setting is disabled.
- (void)checkPremove:(int)scenario {
    BOOL flipped = scenario >= 4;
    [self configureSide:flipped];
    _premoveCase = scenario;
    _queued = nil;
    BOOL mate = scenario == 3;
    _moveNumber = scenario == 5 ? 7 : flipped ? 9 : mate ? 41 : 15;
    auto options = _player.options;
    options.safePremoves = YES;
    options.input = flipped ? autoplay::Input::Automatic : autoplay::Input::Tap;
    options.alternateEnabled = YES;
    options.alternatePercent = 100;
    NSString *root = mate ? @"7k/8/5K2/6Q1/8/8/8/8 b - - 0 40" : @"4k3/8/8/4p3/3Q4/2P5/8/4K3 b - - 0 14";
    if (flipped) root = @"4k3/8/2p5/3q4/4P3/8/8/4K3 w - - 0 9";
    if (scenario == 5) root = @"4k3/8/5p2/4q3/3P4/8/8/4K3 w - - 0 7";
    [self observe:root];
    if (flipped) {
        [_player menuOpened];
        [_player menuClosed];
    } else [_player preparePremoves];
    // A real release invokes resolvePremove on the following run loop.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (self.completion && self.premoveCase == scenario) [self finish:@"Premove did not complete"];
    });
}

- (void)resolvePremove {
    int scenario = _premoveCase;
    if (!_player.hasPreparedPremoves || ![_player.preparedText hasPrefix:@"Sent "]) {
        [self finish:@"Gesture did not reach sent state"]; return;
    }
    NSString *trigger = scenario == 5 ? @"d4e5" : scenario == 4 ? @"e4d5" : scenario == 3 ? @"h8h7" :
                        scenario == 1 ? @"e8f7" : @"e5d4";
    NSString *next = apply(_position, trigger);
    NSString *final = apply(next, _queued);
    if (!next || (final != nil) != (scenario != 1)) { [self finish:@"Unsafe native reply"]; return; }
    _expected = scenario == 1 ? @"e1f2" : _queued;
    EngineCancel();
    if (scenario != 3) {
        [self observe:next];
        BOOL offered = [_player offerPremove:next board:self];
        if (offered != (scenario != 1) || _selected >= 0) {
            [self finish:@"Unexpected input before host queue resolved"]; return;
        }
    }
    if (scenario == 1) {
        _player.options.typicalTime = 0;
        [_player offer:_expected alternative:nil fen:next board:self choices:autoplay::Choices{}];
    } else if (scenario != 2) {
        // Scenario 3 coalesces both plies. Black publishes them separately.
        [self observe:final];
        if (_player.completed != _moveNumber || ![_player.lastMove hasPrefix:_queued] ||
            ![_player.lastMove containsString:@"Premove confirmed"]) {
            [self finish:@"Host premove was not confirmed"]; return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 550 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (self.selected >= 0 || self.releases) { [self finish:@"Duplicate premove"]; return; }
            if (scenario == 5) [self beginSide:NO];
            else [self checkPremove:scenario + 1];
        });
    } // Scenario 2 ignores the native gesture and waits for normal input.
}

- (void)beginSide:(BOOL)black {
    [self configureSide:black];
    _premoveCase = 0;
    [self observe:firstPosition];
    NSArray<NSString *> *opening = @[@"e2e4", @"e7e5", @"g1f3", @"b8c6", @"f1c4", @"f8c5",
                                     @"e1g1", @"g8f6", @"d2d3", @"d7d6", @"b1c3"];
    for (int i = 0; i < 10 + black; ++i) {
        NSString *move = opening[i];
        if (i % 2 == black) {
            if (!_player.hidingHints || _player.completed != i / 2) {
                [self finish:@"Opening ended too soon"];
                return;
            }
            [_player offer:move alternative:nil fen:_position board:self choices:autoplay::Choices{}];
            [_player manualTouch:self];
        }
        NSString *after = apply(_position, move);
        if (!after || _selected >= 0 || _releases) { [self finish:@"Unexpected input during opening"]; return; }
        [self observe:after];
    }
    if (_player.hidingHints || _player.inOpening || _player.completed != 5 || !_player.canSkip ||
        ![_player.clockText containsString:@"10:00"]) {
        [self finish:@"Wrong handoff turn or player clock"];
        return;
    }
    if (black) [self maia:YES];
    else [self stockfish:YES];
}

- (void)maia:(BOOL)ourTurn {
    NSString *fen = _position;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        MaiaGo(fen.UTF8String, 1500, 1500, ^(MaiaResult result) {
            bool ok = validPolicy(fen, result);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!ok) { [self finish:@"Maia prediction was invalid"]; return; }
                if (!ourTurn) {
                    if (self.player.canPlayOnce || self.releases != 2) { [self finish:@"Opponent played on our board"]; return; }
                    [self beginSide:YES];
                    return;
                }
                self.expected = @(result.move);
                [self.player offer:self.expected alternative:@(result.moves[1]) fen:fen board:self
                           choices:autoplay::Choices{autoplay::maiaAmbiguity(result.policy[0], result.policy[1])}];
            });
        });
    });
}

- (void)stockfish:(BOOL)ourTurn {
    NSString *fen = _position;
    if (!ourTurn) {
        EngineGo(fen.UTF8String, 8, 3500, 3, ^(const EngineLine *lines, int count) {
            bool ok = count == 3;
            for (int i = 0; i < count; ++i)
                if (!apply(fen, @(lines[i].move))) ok = false;
            NSString *reply = ok ? apply(fen, @(lines[0].move)) : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!reply || self.player.canPlayOnce || self.releases != 1) {
                    [self finish:@"Stockfish opponent prediction affected input"];
                    return;
                }
                if (self.moveNumber == 10) { [self finish:nil]; return; }
                // Play the opponent's reply on the fixture. The first three
                // confirmed moves gain three seconds, then the timer drops.
                self.clockLabel.text = @[@"10:03", @"10:06", @"10:09", @"9:54"][self.moveNumber - 6];
                self.selected = -1;
                self.moved = self.releases = 0;
                [self observe:reply];
                if (self.player.completed != self.moveNumber ||
                    [self.player.clockText containsString:@"Increment"] != (self.moveNumber == 8)) {
                    [self finish:@"Clock gain detection did not match the confirmed moves"];
                    return;
                }
                ++self.moveNumber;
                [self maia:YES];
            });
        });
        return;
    }
    double start = NSProcessInfo.processInfo.systemUptime;
    __block int reads = 0;
    __block int limit = 0;
    EngineGoPlayer(fen.UTF8String, 32, 3500, 3, ^int{
        ++reads;
        limit = self.player.searchLimitMs;
        return limit;
    }, ^(const EngineLine *lines, int count) {
        NSString *move = count ? @(lines[0].move) : nil;
        NSString *alt = count > 1 ? @(lines[1].move) : nil;
        auto choices = chess::compareLines(lines, count);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (reads < 2 || !limit || limit > 100 || !move || !apply(fen, move) ||
                NSProcessInfo.processInfo.systemUptime - start > 4) {
                [self finish:@"Stockfish did not return a legal move on a live clock drop"];
                return;
            }
            self.expected = move;
            [self.player offer:move alternative:alt fen:fen board:self choices:choices];
        });
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 80 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        self.clockLabel.text = @"0:03.5";
    });
}

- (int)squareAtTouch:(UITouch *)touch {
    CGPoint point = [touch locationInView:self];
    int x = int(point.x / 40), y = int(point.y / 40);
    return _black ? (7 - x) + 8 * y : x + 8 * (7 - y);
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_selected < 0) _selected = [self squareAtTouch:touches.anyObject];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    ++_moved;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    ++_releases;
    if (!_black && _releases == 1) return;
    int to = [self squareAtTouch:touches.anyObject];
    NSString *played = [NSString stringWithFormat:@"%c%c%c%c", 'a' + _selected % 8, '1' + _selected / 8,
                        'a' + to % 8, '1' + to / 8];
    if (_premoveCase && !_queued) {
        NSString *wanted = _premoveCase == 5 ? @"f6e5" : _premoveCase == 4 ? @"c6d5" :
                           _premoveCase == 3 ? @"g5g7" : @"c3d4";
        if (![played isEqual:wanted] ||
            _moved != (_black ? 8 : 0) || _player.canPlayOnce) {
            [self finish:@"Wrong opponent-turn gesture"]; return;
        }
        _queued = played;
        _selected = -1;
        _moved = _releases = 0;
        dispatch_async(dispatch_get_main_queue(), ^{ [self resolvePremove]; });
        return;
    }
    NSString *after = apply(_position, played);
    if (!after || ![played isEqualToString:_expected] || _moved != (_black ? 8 : 0)) {
        [self finish:@"Delivered squares differed from engine move"];
        return;
    }
    [self observe:after];
    if (_player.completed != _moveNumber || ![_player.lastMove hasPrefix:played]) {
        [self finish:@"The delivered move was not confirmed"];
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.premoveCase) {
            if ([self.player.lastMove containsString:@"Premove"] != (self.premoveCase != 1)) {
                [self finish:@"Premove status did not match the delivered move"]; return;
            }
            [self checkPremove:self.premoveCase + 1];
        } else if (self.black) [self stockfish:NO];
        else [self maia:NO];
    });
}
@end

void RunEngineGame(UIView *container, UILabel *clock, void (^done)(NSString *)) {
    auto board = [[EngineBoard alloc] initWithFrame:CGRectMake(12, 110, 320, 320)];
    board.clockLabel = clock;
    board.completion = done;
    [container addSubview:board];
    [board start];
}
