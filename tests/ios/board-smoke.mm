#import "Menu/Motion.h"
#import "Menu/CapturePrivacy.h"
#import "Menu/Launcher.h"
#import "engine.h"
#import <UIKit/UIKit.h>
#import "AutoPlay/NewGameQueue.h"
#import "AutoPlay/BoardHUD.h"
#import "AutoPlay/ResultReader.h"
#import "AutoPlay/PlayerClock.h"
#include "AutoPlay/Position.h"
#include "StockfishBridge.h"

using namespace autoplay;

static NSString *const start = @"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";
static NSString *const e4 = @"rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1";
static NSString *const d4 = @"rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR b KQkq d3 0 1";
static NSString *const sicilian = @"rnbqkbnr/pp1ppppp/8/2p5/4P3/8/PPPP1PPP/RNBQKBNR w KQkq c6 0 2";
static NSString *const e5 = @"rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq e6 0 2";
static NSString *const promotion = @"4k3/6P1/8/8/8/8/8/4K3 w - - 0 32";
static NSString *const promoted = @"4k1N1/8/8/8/8/8/8/4K3 b - - 0 32";
static NSString *const blackPawn = @"5k2/8/8/8/8/8/pK6/8 b - - 0 32";
static NSString *blackPromotion(NSInteger piece) {
    return [NSString stringWithFormat:@"5k2/8/8/8/8/8/1K6/%@7 w - - 0 33", [@"qrbn" substringWithRange:NSMakeRange(piece, 1)]];
}
static NSString *const forced = @"k7/8/8/r7/r6K/r7/4P3/8 w - - 0 9";
static NSString *const escaped = @"k7/8/8/r7/r3P2K/r7/8/8 b - - 0 9";

static NSString *document(NSString *file) {
    return [[NSHomeDirectory() stringByAppendingPathComponent:@"Documents"] stringByAppendingPathComponent:file];
}
static int currentScenario;
static NSMutableArray<NSString *> *failures;
static void check(bool passed, const char *expression, int line) {
    if (passed) return;
    NSString *error = [NSString stringWithFormat:@"Scenario %d FAIL at %d: %s", currentScenario, line, expression];
    if (!failures) failures = [NSMutableArray array];
    [failures addObject:error];
    [[failures componentsJoinedByString:@"\n"] writeToFile:document(@"failures") atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSLog(@"%@",error);
}
#define CHECK(expr) check(bool(expr), #expr, __LINE__)

static void later(int ms, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, ms * NSEC_PER_MSEC), dispatch_get_main_queue(), block);
}

#if CH_ENGINE_TEST
void RunEngineGame(UIView *container, UILabel *clock, void (^done)(NSString *));
#else
// Fast UI-only mode works without downloading the model or Stockfish.
void EnginePreparePremoves(const char *, PlanProgress) {}
void EngineCheckOpening(const char *, const std::vector<std::string>&, int, void (^done)(NSString *)) { done(nil); }

bool chess::inspectMove(const char *fen, const char *move, Decision& d, std::string& after) {
    Board board;
    if (!readBoard(fen, board)) return false;
    d.legal = board.moveNumber == 9 ? 1 : 20;
    d.moveNumber = board.moveNumber;
    d.pieces = board.pieces;
    if (std::string(move) == "e2e4" && !board.turn)
        after = board.moveNumber == 9 ? escaped.UTF8String : e4.UTF8String;
    else if (std::string(move) == "d2d4" && !board.turn) after = d4.UTF8String;
    else if (std::string(move) == "c7c5" && board.turn) after = sicilian.UTF8String;
    else if (std::string(move) == "e7e5" && board.turn) after = e5.UTF8String;
    else if (std::string(move) == "g7g8n" && !board.turn) {
        after = promoted.UTF8String;
        d.promotion = true;
    } else if (std::string(move).substr(0, 4) == "a2a1" && board.turn) {
        after = blackPromotion(std::string("qrbn").find(move[4])).UTF8String;
        d.promotion = true;
    } else return false;
    return true;
}

std::string chess::nextPosition(const char *previous, const char *placement, bool, std::string *) {
    if (std::string(previous) == e4.UTF8String &&
        std::string(e5.UTF8String).find(std::string(placement) + " ") == 0) return e5.UTF8String;
    return {};
}
#endif

enum Scenario {
    Normal, Stuck, DirectDrag, TapOnly, Delayed, NoEvidence, PlayOnce, Skip, Hold,
    Pause, Menu, BlackOpening, WhiteOpening, ClockDrop, ClockZero, WrongTurn,
    Forced, NotForced, Covered, Replaced, Rotate, CancelTouch, Promote, UnclearPromotion,
    Illegal, CoveredAfterSelection, ClockDuringTouch, Preflight, CorrectedFEN, CorrectedDuringTouch,
    ConfirmBeforeRetry, FastReply, Resume, EarlyHandoff, Hurry, ClockOff, WrongClockZero,
    OnlyOneInOpening, MissedTurn, ManualBeforeOffer, Transient, Unsettled, BusyRetry,
    Takeback, Syncing, LateClock, MissingClock, BypassMissingClock, OffWithoutClock,
    EstimatedClock, ManualDuringClockWait, CoveredDestination, CoveredDrag, CoveredPlace,
    HeldForTurn, ReleasedBeforeTurn, ExternalAtSelection, LateDuringRetry,
    DetachedSource, DetachedDestination, DetachedUnverified, LatePromotion,
    GridQueen, GridRook, GridBishop, GridKnight, GermanQueen, IncompleteGrid,
    LondonBook, SicilianBook, LauncherDrag, PixelShift, TemporaryLayout, MovedBoard,
    VerifiedShift, ShiftThenChange, EquivalentEP, CountersAtSelection, LateReady, SlidingBoard,
    ReattachBeforeOffer, ReattachNoPoll, ReattachChanged, ReattachAtPoll, ResumeDelay, ResumeGesture,
    ResumeAfterDelivery, ResumeChanged, ResumeManual, ResumeDisabled, ResumeStale, ResumeSearch, Total
};

static bool gridTest(Scenario s) { return s >= GridQueen && s <= IncompleteGrid; }

// Some boards replace the tapped piece view while rendering its highlight.
@interface TransientSquare : UIView
@property(nonatomic) int began, cancelled;
@end
@implementation TransientSquare
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    ++_began;
    [self removeFromSuperview];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    ++_cancelled;
}
@end

@interface TestFinger : UITouch
@property(nonatomic, weak) UIView *owner;
@property(nonatomic) UITouchPhase current;
@property(nonatomic) CGPoint point;
@end
@implementation TestFinger
- (CGPoint)locationInView:(UIView *)view { return _point; }
- (UIView *)view { return _owner; }
- (UITouchPhase)phase { return _current; }
@end

@interface TestHold : UILongPressGestureRecognizer
@property(nonatomic) UIGestureRecognizerState phase;
@property(nonatomic) CGPoint point;
@end
@implementation TestHold
- (UIGestureRecognizerState)state { return _phase; }
- (CGPoint)locationInView:(UIView *)view { return _point; }
@end
@interface CHLauncherWindow (Testing)
- (void)press:(UILongPressGestureRecognizer *)press;
@end

@interface TestBoard : UIView
@property(nonatomic, strong) CHAutoPlayer *player;
@property(nonatomic, strong) NSMutableArray<UITouch *> *contacts;
@property(nonatomic, strong) UIView *highlight;
@property(nonatomic, strong) UIView *cover;
@property(nonatomic, weak) UILabel *clockLabel;
@property(nonatomic, strong) NSString *position;
@property(nonatomic) NSInteger releases;
@property(nonatomic) NSInteger moves;
@property(nonatomic) NSInteger cancelled;
@property(nonatomic) NSTimeInterval turnStarted, lastRelease;
@property(nonatomic) NSInteger playerColor;
@property(nonatomic) BOOL flipped;
@property(nonatomic) Scenario test;
@property(nonatomic) CGPoint previous;
@end

@implementation TestBoard
- (void)observe:(NSString *)fen {
    [_player observe:fen board:self player:_playerColor flipped:_flipped fresh:YES];
}
- (void)choose:(UIButton *)button {
    if (gridTest(_test)) {
        CHECK(_test != IncompleteGrid && button.tag == (_test == GermanQueen ? 0 : _test - GridQueen));
        [self observe:blackPromotion(button.tag)];
        return;
    }
    CHECK([button.accessibilityLabel isEqual:@"Promote to Knight"]);
    [self observe:promoted];
}
- (void)showPromotion {
    if (gridTest(_test)) {
        UIView *picker = [[UIView alloc] initWithFrame:CGRectMake(110, 110, 100, 100)];
        for (int i = 0; i < (_test == IncompleteGrid ? 3 : 4); ++i) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
            b.frame = CGRectMake(i % 2 * 50, i / 2 * 50, 50, 50);
            b.tag = _test == GermanQueen ? 3 - i : i;
            if (_test == GermanQueen) b.accessibilityLabel = @[@"Dame", @"Turm", @"Läufer", @"Springer"][b.tag];
            [b addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
            [picker addSubview:b];
        }
        [self addSubview:picker];
        return;
    }
    for (int i = 0; i < 2; ++i) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(235, 4 + 50 * i, 80, 40);
        b.accessibilityLabel = i ? @"Promote to Knight" : @"Promote to Queen";
        [b addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:b];
    }
}
- (CGPoint)expected:(BOOL)destination {
    if (_test == LondonBook || _test == SicilianBook)
        return CGPointMake(_test == LondonBook ? 140 : 220, destination ? 180 : 260);
    if (gridTest(_test)) return CGPointMake(300, destination ? 20 : 60);
    if (_test == Promote || _test == UnclearPromotion || _test == LatePromotion)
        return CGPointMake(260, destination ? 20 : 60);
    return CGPointMake(_flipped ? 140 : 180, destination ? 180 : 260);
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = touches.anyObject;
    CHECK(touch.phase == UITouchPhaseBegan && touch.view == self);
    if (_test == SlidingBoard) CHECK(NSProcessInfo.processInfo.systemUptime - _turnStarted >= .18);
    CHECK([[event touchesForWindow:self.window] containsObject:touch]);
    CHECK([[event touchesForView:self] containsObject:touch]);
    CHECK(![_contacts containsObject:touch]);
    _previous = [touch locationInView:self];
    CHECK(CGPointEqualToPoint([self expected:_contacts.count == 1 && _test != DetachedDestination &&
                                              _test != ResumeGesture && _test != VerifiedShift], _previous));
    [_contacts addObject:touch];
    // Selection redraws the square before the tap ends.
    _highlight = [[UIView alloc] initWithFrame:CGRectMake(_previous.x - 8, _previous.y - 8, 16, 16)];
    [self addSubview:_highlight];
    if (_test == CoveredPlace && _contacts.count == 2) [self.superview addSubview:_cover];
    if (_test == CancelTouch) later(1, ^{ [self.player manualTouch:self]; });
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CHECK(self.player.draggingPiece);
    UITouch *touch = touches.anyObject;
    CHECK(touch == _contacts.lastObject && touch.phase == UITouchPhaseMoved);
    CHECK(CGPointEqualToPoint(_previous, [touch previousLocationInView:self]));
    _previous = [touch locationInView:self];
    ++_moves;
    if (_test == CoveredDrag && _moves == 2) [self.superview addSubview:_cover];
    if (_test == LateDuringRetry && _moves == 2) [self observe:e4];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CHECK(touches.anyObject.phase == UITouchPhaseCancelled);
    ++_cancelled;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CHECK(!self.player.draggingPiece);
    UITouch *touch = touches.anyObject;
    CHECK(touch.phase == UITouchPhaseEnded && touch == _contacts.lastObject);
    [_highlight removeFromSuperview];
    ++_releases;
    _lastRelease = NSProcessInfo.processInfo.systemUptime;
    if (_releases == 1 && !_moves) {
        // Tie these changes to the first real release, including a cold
        // layout pass that can delay the start of the first touch.
        if (_test == CoveredAfterSelection) [self.superview addSubview:_cover];
        if (_test == ClockDuringTouch) _clockLabel.text = @"0:00";
        if (_test == PixelShift) self.frame = CGRectOffset(self.frame, 0, 1);
        if (_test == TemporaryLayout || _test == MovedBoard || _test == VerifiedShift || _test == ShiftThenChange) {
            CGRect original = self.frame;
            self.frame = CGRectOffset(original, 0, 15);
            if (_test == TemporaryLayout) later(270, ^{ self.frame = original; });
        }
        if (_test == ExternalAtSelection) [self observe:e4];
        if (_test == Pause || _test == ResumeGesture) [_player resignActive];
        if (_test == Rotate) { self.flipped = !self.flipped; [self observe:self.position]; }
        if (_test == CorrectedDuringTouch) [self observe:[self.position stringByReplacingOccurrencesOfString:@"KQkq" withString:@"-"]];
        if (_test == EquivalentEP) [self observe:[self.position stringByReplacingOccurrencesOfString:@" e3 " withString:@" - "]];
        if (_test == CountersAtSelection) [self observe:start];
        return;
    }
    CHECK(CGPointEqualToPoint([touch locationInView:self], [self expected:YES]));
    if (_test == ResumeAfterDelivery) { [_player resignActive]; return; }
    if (_test == NoEvidence || _test == UnclearPromotion) return;
    if (_test == Promote || gridTest(_test)) { [self showPromotion]; return; }
    if (_test == LatePromotion) { later(560, ^{ [self showPromotion]; }); return; }
    if (_test == FastReply) { [self observe:e5]; return; }
    if (_test == Forced) { [self observe:escaped]; return; }
    if ((_test == Stuck || _test == TapOnly || _test == Delayed || _test == ConfirmBeforeRetry ||
         _test == LateDuringRetry || _test == BusyRetry) && !_moves) {
        later(220, ^{ [self observe:self.position]; });
        if (_test == Delayed) later(550, ^{ [self observe:e4]; });
        return;
    }
    if (_test == LondonBook) [self observe:d4];
    else if (_test == SicilianBook) [self observe:sicilian];
    else if (_test == WhiteOpening) [self observe:[e4 stringByReplacingOccurrencesOfString:@"0 1" withString:@"0 6"]];
    else if (_test == BlackOpening) [self observe:[e5 stringByReplacingOccurrencesOfString:@"0 2" withString:@"0 7"]];
    else if (_test == Stuck && _releases == 4) [self observe:[e5 stringByReplacingOccurrencesOfString:@"0 2" withString:@"0 3"]];
    else [self observe:_playerColor ? e5 : e4];
}
@end

#include "menu-smoke.inc"

// Mirror the outlet and action declared in CHStandardGameOverView~iphone.nib.
@interface CHStandardGameOverView : UIView
@property(nonatomic, weak) UIButton *createNewGameButton;
@property(nonatomic) int starts;
@end
@implementation CHStandardGameOverView
- (void)newGame:(UIButton *)sender { ++_starts; }
@end

@interface CHLiveGameOverView : UIView
@property(nonatomic, weak) UIButton *startNewGameButton;
@property(nonatomic) int starts;
@end
@implementation CHLiveGameOverView
- (void)newGameTapped { ++_starts; }
@end

@interface ResultAction : UIAccessibilityElement
@property(nonatomic) int attempts;
@end
@implementation ResultAction
- (BOOL)accessibilityActivate { return ++_attempts>1; }
@end

@interface RenderedSheet : UIView
@property(nonatomic) int taps;
@property(nonatomic) CGPoint lastPoint;
@end
@implementation RenderedSheet
- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {}
- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    _lastPoint=[touches.anyObject locationInView:self];
    ++_taps;
}
@end

@interface TestDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@property(nonatomic, strong) UILabel *top;
@property(nonatomic, strong) UILabel *bottom;
@end

@implementation TestDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    self.top = [[UILabel alloc] initWithFrame:CGRectMake(230, 72, 90, 28)];
    self.bottom = [[UILabel alloc] initWithFrame:CGRectMake(230, 440, 90, 28)];
    for (UILabel *clock in @[self.top, self.bottom]) [self.window.rootViewController.view addSubview:clock];
    return YES;
}
- (void)applicationDidBecomeActive:(UIApplication *)app {
    static BOOL started;
    if (started) return;
    started = YES;
    [self checkNewGame];
    [self checkRenderedResult];
    [self checkBoardHUD];
    [self run:Normal];
}
- (void)checkNewGame {
    UIView *dialog = [[UIView alloc] initWithFrame:CGRectMake(0, 100, 320, 340)];
    [self.window.rootViewController.view addSubview:dialog];
    __block int queued = 0, unexpected = 0;
    auto action = ^UIButton *(NSString *title, CGRect rect, bool next) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = rect;
        [b setTitle:title forState:UIControlStateNormal];
        [b addAction:[UIAction actionWithHandler:^(UIAction *) {
            if (next) ++queued;
            else ++unexpected;
        }] forControlEvents:UIControlEventTouchUpInside];
        [dialog addSubview:b];
        return b;
    };
    UILabel *result = [[UILabel alloc] initWithFrame:CGRectMake(20, 0, 280, 44)];
    result.text = @"Weiß gewinnt";
    [dialog addSubview:result];
    UIButton *review = action(@"Partie-Analyse", CGRectMake(10, 70, 300, 50), false);
    UIButton *rematch = action(@"Revanche", CGRectMake(10, 130, 145, 50), false);
    UIButton *next = action(@"Neue 3 + 2", CGRectMake(165, 130, 145, 50), true);
    UIButton *ad = action(@"Play Now", CGRectMake(10, 240, 300, 50), false);
    // No class hook or queue instance. Find an already presented German
    // sheet solely by its visible title and actions.
    result.text = @"Schwarz gewinnt";
    CHECK(CHFindResultDialog(self.window, 0) == dialog);
    CHECK([CHResultText(CHFindResultDialog(self.window, 0), 0) isEqual:@"LOSS"]);
    CHECK([CHResultText(CHFindResultDialog(self.window, 1), 1) isEqual:@"WIN"]);
    result.text = @"Du hast gewonnen!";
    CHECK([CHResultText(CHFindResultDialog(self.window, 0), 0) isEqual:@"WIN"]);
    result.text = nil;
    result.accessibilityLabel = @"Schwarz gewinnt, durch Aufgabe";
    CHECK([CHResultText(CHFindResultDialog(self.window, 0), 0) isEqual:@"LOSS"]);
    result.accessibilityLabel = nil;
    result.text = @"Weiß gewinnt";
    dialog.hidden = YES;
    CHECK(!CHFindResultDialog(self.window, 0));
    dialog.hidden = NO;
    rematch.hidden = review.hidden = YES;
    CHECK(!CHFindResultDialog(self.window, 0));
    rematch.hidden = review.hidden = NO;
    auto cancelButton = [&]() -> UIButton * {
        NSMutableArray<UIView *> *stack = [self.window.subviews mutableCopy];
        while (stack.count) {
            UIView *v = stack.lastObject;
            [stack removeLastObject];
            if ([v.accessibilityIdentifier isEqual:@"AutoNewGameCancel"]) return (UIButton *)v;
            [stack addObjectsFromArray:v.subviews];
        }
        return nil;
    };
    CHNewGameQueue *queue = [CHNewGameQueue new];
    auto poll = [&](double t) {
        [self.window layoutIfNeeded];
        [queue pollAt:t enabled:YES];
    };
    poll(0);
    CHECK(!cancelButton());
    [queue observePosition:e4 inWindow:self.window];
    [queue pollAt:1 enabled:NO];
    CHECK(!cancelButton());
    CHECK(queue.bannerOpacity == 1);
    queue.bannerOpacity = 0;
    poll(2);
    CHECK(cancelButton() && cancelButton().alpha == 0);
    CHECK([cancelButton().currentTitle containsString:@"3+2"]);
    queue.bannerOpacity = .5;
    CHECK(cancelButton().alpha == .5);
    poll(4.99);
    CHECK(!queued);
    poll(5);
    poll(9);
    CHECK(queued == 1 && !cancelButton());

    auto anotherGame = [&](double t) {
        dialog.hidden = YES;
        [queue observePosition:start inWindow:self.window];
        poll(t);
        [queue observePosition:e5 inWindow:self.window];
        dialog.hidden = NO;
    };
    anotherGame(10);
    poll(11);
    CHECK(cancelButton() && cancelButton().alpha == .5);
    [cancelButton() sendActionsForControlEvents:UIControlEventTouchUpInside];
    poll(14);
    poll(17);
    CHECK(queued == 1 && !cancelButton());

    anotherGame(17.5);
    result.hidden = YES;
    [review setTitle:@"Game Review" forState:UIControlStateNormal];
    [rematch setTitle:@"Rematch" forState:UIControlStateNormal];
    [next setTitle:@"New 5 | 3" forState:UIControlStateNormal];
    rematch.hidden = YES;
    poll(18);
    CHECK(!cancelButton());
    rematch.hidden = NO;
    review.hidden = YES;
    poll(19);
    CHECK(!cancelButton());
    review.hidden = NO;
    next.enabled = NO;
    poll(20);
    CHECK(!cancelButton());
    next.enabled = YES;
    [ad setTitle:@"New 1 + 0" forState:UIControlStateNormal];
    poll(21);
    CHECK(!cancelButton());
    [ad setTitle:@"Play Now" forState:UIControlStateNormal];
    poll(22);
    CHECK([cancelButton().currentTitle containsString:@"5|3"]);
    [next setTitle:@"New 10 min" forState:UIControlStateNormal];
    poll(25);
    CHECK(queued == 1 && !cancelButton());
    anotherGame(25.5);
    poll(26);
    CHECK(cancelButton());
    UIView *cover = [[UIView alloc] initWithFrame:next.frame];
    [dialog addSubview:cover];
    poll(29);
    [cover removeFromSuperview];
    CHECK(!cancelButton() && queued == 1);
    anotherGame(29.5);
    poll(30);
    poll(33);
    CHECK(queued == 2 && !unexpected && !cancelButton());
    anotherGame(34);
    result.hidden = NO;
    result.text = @"Du hast gewonnen!";
    review.hidden = YES;
    [rematch setTitle:@"Revanche" forState:UIControlStateNormal];
    [next setTitle:@"Neue 3 + 2" forState:UIControlStateNormal];
    poll(35);
    poll(38);
    CHECK(queued == 3 && !unexpected);
    anotherGame(39);
    result.text = @"Spiel abgebrochen";
    rematch.hidden = YES;
    next.frame = CGRectMake(10, 70, 300, 50);
    CHECK([CHResultText(CHFindResultDialog(self.window, 0), 0) isEqual:@"ABORT"]);
    poll(40);
    CHECK([cancelButton().currentTitle containsString:@"3+2"]);
    poll(43);
    poll(48);
    CHECK(queued == 4 && !unexpected);
    [dialog removeFromSuperview];

    // The ad-supported live sheet uses a different outlet and a zero-argument
    // action. The button can be rebuilt after the sheet starts animating.
    CHNewGameQueue *live = [CHNewGameQueue new];
    auto sheet = [[CHLiveGameOverView alloc] initWithFrame:CGRectMake(0, 100, 320, 340)];
    [self.window.rootViewController.view addSubview:sheet];
    auto liveButton = ^UIButton *{
        UIButton *game = [UIButton buttonWithType:UIButtonTypeCustom];
        game.frame = CGRectMake(162, 130, 148, 50);
        [game setTitle:@"Neue 3 + 2" forState:UIControlStateNormal];
        [game addTarget:sheet action:@selector(newGameTapped) forControlEvents:UIControlEventPrimaryActionTriggered];
        [sheet addSubview:game];
        return game;
    };
    UIButton *original = liveButton();
    sheet.startNewGameButton = original;
    live.resultView = CHFindResultDialog(self.window, 0);
    CHECK(live.resultView == sheet);
    [live pollAt:0 enabled:YES];
    CHECK(cancelButton());
    [live pollAt:1 enabled:NO];
    CHECK(!cancelButton());
    [live pollAt:2 enabled:YES];
    CHECK(cancelButton());
    [original removeFromSuperview];
    UIButton *replacement = liveButton();
    // Verify action discovery even before the outlet has been reconnected.
    sheet.startNewGameButton = nil;
    [live pollAt:4 enabled:YES];
    CHECK(!cancelButton() && !sheet.starts);
    [live pollAt:5 enabled:YES];
    CHECK(cancelButton());
    replacement.enabled = NO;
    [live pollAt:7 enabled:YES];
    CHECK(!cancelButton() && !sheet.starts);
    replacement.enabled = YES;
    [live pollAt:8 enabled:YES];
    [live pollAt:10.9 enabled:YES];
    CHECK(cancelButton() && !sheet.starts);
    [live pollAt:11 enabled:YES];
    [live pollAt:15 enabled:YES];
    CHECK(sheet.starts == 1 && !cancelButton());
    [sheet removeFromSuperview];
    live.resultView = nil;
    [self.window.rootViewController.view addSubview:sheet];
    live.resultView = sheet;
    [live pollAt:16 enabled:YES];
    CHECK(cancelButton());
    [cancelButton() sendActionsForControlEvents:UIControlEventTouchUpInside];
    [live pollAt:17 enabled:YES];
    [live pollAt:21 enabled:YES];
    CHECK(!cancelButton() && sheet.starts == 1);
    [sheet removeFromSuperview];
    live.resultView = nil;

    // Early abort with no position, localized title and no rematch, followed
    // by a new result with the same position. Verify both outlet and action.
    CHNewGameQueue *native = [CHNewGameQueue new];
    for (int i = 0; i < 2; ++i) {
        auto modal = [[CHStandardGameOverView alloc] initWithFrame:CGRectMake(0, 100, 320, 340)];
        [self.window.rootViewController.view addSubview:modal];
        UIButton *game = [UIButton buttonWithType:UIButtonTypeCustom];
        [game setTitle:i ? @"Neue 10 Min." : @"Nouvelle partie" forState:UIControlStateNormal];
        game.frame = CGRectMake(10, 70, 300, 50);
        [modal addSubview:game];
        native.resultView = modal;
        CHECK(CHFindResultDialog(self.window, 0) == modal);
        if (!i) modal.createNewGameButton = game;
        [game addTarget:modal action:@selector(newGame:) forControlEvents:UIControlEventTouchUpInside];
        [native pollAt:50 + 10*i enabled:YES];
        CHECK(cancelButton());
        [native observePosition:start inWindow:self.window];
        [native pollAt:53 + 10*i enabled:YES];
        [native pollAt:57 + 10*i enabled:YES];
        CHECK(modal.starts == 1 && !cancelButton());
        [modal removeFromSuperview];
        native.resultView = nil;
        if (i) {
            // The host can reuse the same result view after another abort.
            [self.window.rootViewController.view addSubview:modal];
            native.resultView = modal;
            [native pollAt:70 enabled:YES];
            [native pollAt:73 enabled:YES];
            CHECK(modal.starts == 2 && !cancelButton());
            [modal removeFromSuperview];
            native.resultView = nil;
        }
    }
}
- (void)checkRenderedResult {
    // Reproduce the one-minute result without a native result class or UILabels.
    auto sheet = [[RenderedSheet alloc] initWithFrame:self.window.bounds];
    [self.window.rootViewController.view addSubview:sheet];
    CGFloat width = sheet.bounds.size.width;
    auto label = ^UIAccessibilityElement *(NSString *text, CGFloat x, CGFloat y, CGFloat w) {
        UIAccessibilityElement *item = [[UIAccessibilityElement alloc] initWithAccessibilityContainer:sheet];
        item.accessibilityLabel = text;
        item.accessibilityFrameInContainerSpace = CGRectMake(width*x, y, width*w, 35);
        item.accessibilityTraits = UIAccessibilityTraitStaticText;
        return item;
    };
    auto title = label(@"Du hast gewonnen!", .15, 85, .7);
    auto review = label(@"Partie-Analyse", .1, 347, .8);
    auto rematch = label(@"Revanche", .1, 419, .39);
    auto next = label(@"Neue 1 Min", .51, 419, .39);
    next.accessibilityTraits = UIAccessibilityTraitButton;
    auto ad = label(@"Shop Now", .1, 631, .8);
    sheet.accessibilityElements = @[title,review,rematch,next,ad];
    UIButton *control = [UIButton buttonWithType:UIButtonTypeCustom];
    control.frame = next.accessibilityFrameInContainerSpace;
    [sheet addSubview:control];
    __block int queued = 0;
    [control addAction:[UIAction actionWithHandler:^(UIAction *) { ++queued; }]
        forControlEvents:UIControlEventTouchUpInside];
    CHScreenResult *match = CHAccessibleResult(self.window, 0);
    CHECK([match.outcome isEqual:@"WIN"] && [match.time isEqual:@"1min"]);
    CHECK(match.button == control && match.stillVisible);
    auto queue = [CHNewGameQueue new];
    queue.resultView = match.host;
    queue.screenResult = match;
    [queue pollAt:0 enabled:YES];
    [queue pollAt:2.99 enabled:YES];
    CHECK(queued == 0);
    [queue pollAt:3 enabled:YES];
    [queue pollAt:7 enabled:YES];
    CHECK(queued == 1);
    title.accessibilityLabel = @"Schwarz gewinnt";
    CHECK([CHAccessibleResult(self.window, 0).outcome isEqual:@"LOSS"]);
    CHECK([CHAccessibleResult(self.window, 1).outcome isEqual:@"WIN"]);
    // Completed game with a touch-up animation and a separate primary action.
    next.accessibilityLabel=@"Neue 3 + 2";
    __block int primary=0;
    [control addAction:[UIAction actionWithHandler:^(UIAction *) { ++primary; }]
        forControlEvents:UIControlEventPrimaryActionTriggered];
    queue.resultView=nil;
    match=CHAccessibleResult(self.window,0);
    queue.resultView=match.host;
    queue.screenResult=match;
    [queue pollAt:10 enabled:YES];
    [queue pollAt:13 enabled:YES];
    [queue pollAt:15 enabled:YES];
    CHECK(primary==1 && queued==1);
    // A rendered row has one hit view for both actions. It must receive
    // the actual New Game coordinate even after a button view is rebuilt.
    queue.resultView=nil;
    match=CHAccessibleResult(self.window,0);
    queue.resultView=match.host;
    queue.screenResult=match;
    [queue pollAt:20 enabled:YES];
    [control removeFromSuperview];
    match=CHAccessibleResult(self.window,0);
    match.element=nil; // OCR path
    queue.screenResult=match;
    [queue pollAt:23 enabled:YES];
    [queue pollAt:25 enabled:YES];
    CHECK(sheet.taps==1 && CGPointEqualToPoint(sheet.lastPoint,match.center));
    CHECK(sheet.lastPoint.x>width*.5 && sheet.lastPoint.y<500);
    // Only the virtual action is accessible. OCR supplies the rest of the sheet.
    UIView *host=[[UIView alloc] initWithFrame:sheet.bounds];
    [sheet addSubview:host];
    ResultAction *virtualAction=[[ResultAction alloc] initWithAccessibilityContainer:host];
    virtualAction.accessibilityLabel=next.accessibilityLabel;
    virtualAction.accessibilityFrameInContainerSpace=next.accessibilityFrameInContainerSpace;
    virtualAction.accessibilityTraits=UIAccessibilityTraitButton;
    sheet.accessibilityElements=@[virtualAction];
    NSMutableArray *lines=[NSMutableArray array];
    for (UIAccessibilityElement *item in @[title,review,rematch,next]) {
        CHResultLine *line=[CHResultLine new];
        line.text=item.accessibilityLabel;
        line.frame=item.accessibilityFrameInContainerSpace;
        [lines addObject:line];
    }
    queue.resultView=nil;
    match=CHRenderedResult(self.window,lines,0);
    CHECK(match.element==virtualAction && [match.outcome isEqual:@"LOSS"]);
    queue.resultView=match.host;
    queue.screenResult=match;
    for (double t : {30.,33.,33.5,34.,36.}) [queue pollAt:t enabled:YES];
    CHECK(virtualAction.attempts==2 && sheet.taps==1);
    [host removeFromSuperview];
    [sheet addSubview:control];
    sheet.accessibilityElements = @[title,review,next,ad];
    CHECK(!CHAccessibleResult(self.window, 0));
    title.accessibilityLabel = @"Spiel abgebrochen";
    next.accessibilityLabel = @"Neue 3 + 2";
    next.accessibilityFrameInContainerSpace = CGRectMake(width*.1, 145, width*.8, 40);
    control.frame = next.accessibilityFrameInContainerSpace;
    sheet.accessibilityElements = @[title,next,ad];
    CHECK([CHAccessibleResult(self.window, 0).outcome isEqual:@"ABORT"]);
    [sheet removeFromSuperview];
    CHECK(!match.stillVisible);
}
- (void)checkBoardHUD {
    CHECK([CHScoreText(-2.4, 0, NO, .29) isEqual:@"-2.4"]);
    CHECK([CHScoreText(2.4, 0, NO, .71) isEqual:@"+2.4"]);
    CHECK([CHScoreText(-2.4, 0, YES, .29) isEqual:@"29%"]);
    CHECK([CHScoreText(0, 2, YES, 1) isEqual:@"M2"]);
    CHECK([CHScoreText(0, 1, NO, 1) isEqual:@"M1"]);
    CHECK([CHScoreText(0, -1, NO, 0) isEqual:@"−M1"]);
    CHECK([CHScoreText(0, -3, YES, 0) isEqual:@"−M3"]);
    auto dialog = [UIView new];
    auto title = [UILabel new];
    [dialog addSubview:title];
    title.text = @"Du hast gewonnen!";
    CHECK([CHResultText(dialog, 1) isEqual:@"WIN"]);
    title.text = @"Du hast verloren!";
    CHECK([CHResultText(dialog, 0) isEqual:@"LOSS"]);
    title.text = @"Weiß gewinnt";
    CHECK([CHResultText(dialog, 1) isEqual:@"LOSS"]);
    CHECK([CHResultText(dialog, 0) isEqual:@"WIN"]);
    CHECK(!CHResultText(dialog, -1));
    title.text = @"Black wins";
    CHECK([CHResultText(dialog, 1) isEqual:@"WIN"]);
    title.text = @"Remis";
    CHECK([CHResultText(dialog, 0) isEqual:@"DRAW"]);
    title.text = @"Spiel abgebrochen";
    CHECK([CHResultText(dialog, 0) isEqual:@"ABORT"]);
    title.text = @"You won a piece";
    CHECK(!CHResultText(dialog, 0));
    UIApplication *app = UIApplication.sharedApplication;
    BOOL prior = app.idleTimerDisabled;
    CHAutoPlayer *session = [CHAutoPlayer new];
    session.options.enabled = YES;
    app.idleTimerDisabled = NO;
    [session updateIdleTimer:YES];
    CHECK(app.idleTimerDisabled);
    [session resignActive];
    CHECK(!app.idleTimerDisabled);
    [session becomeActive];
    [session updateIdleTimer:YES];
    CHECK(app.idleTimerDisabled);
    session.options.enabled = NO;
    [session updateIdleTimer:YES];
    CHECK(!app.idleTimerDisabled);
    app.idleTimerDisabled = YES;
    session.options.enabled = YES;
    [session updateIdleTimer:YES];
    [session updateIdleTimer:NO];
    CHECK(app.idleTimerDisabled);
    app.idleTimerDisabled = prior;
    Decision facts;
    CHECK(CHGradeMove(70, 70, 0, facts) == Q_BEST);
    CHECK(CHGradeMove(70, 69, 0, facts) == Q_EXCELLENT);
    CHECK(CHGradeMove(70, 66, 0, facts) == Q_GOOD);
    CHECK(CHGradeMove(70, 63, 0, facts) == Q_INACC);
    CHECK(CHGradeMove(70, 56, 0, facts) == Q_MISTAKE);
    CHECK(CHGradeMove(70, 25, 0, facts) == Q_BLUNDER);
    CHECK(CHGradeMove(80, 50, 0, facts, false, 25) == Q_MISS);
    CHECK(CHGradeMove(70, 70, 2, facts) == Q_BEST);
    CHECK(CHGradeMove(50, 50, 25, facts) == Q_GREAT);
    facts.inCheck = true;
    CHECK(CHGradeMove(70, 70, 2, facts) == Q_BEST);
    for (int i = 0; i < Q_COUNT; ++i) CHECK(![qName(i) isEqual:@"Critical"]);
    facts.materialOffer = true;
    CHECK(CHGradeMove(70, 70, 2, facts) == Q_BRILLIANT);
    facts = {};
    facts.familiar = true;
    CHECK(CHGradeMove(70, 70, 0, facts) == Q_BOOK);
    facts.legal = 1;
    CHECK(CHGradeMove(70, 70, 0, facts) == Q_FORCED);

    auto parent = [[UIView alloc] initWithFrame:CGRectMake(0, 120, 320, 375)];
    [self.window.rootViewController.view addSubview:parent];
    auto board = [[UIView alloc] initWithFrame:CGRectMake(0, 32, 320, 320)];
    board.clipsToBounds = YES;
    [parent addSubview:board];
    auto strip = [CHScoreStrip new];
    for (int dark = 0; dark < 2; ++dark) {
        parent.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        parent.backgroundColor = dark ? UIColor.blackColor : UIColor.whiteColor;
        for (NSString *label in @[@"+0.1", @"−M12", @"100%", @"-12.5"]) {
            CHECK([strip placeAbove:board fraction:dark ? .03 : .97 text:label]);
            CHECK([strip isDescendantOfView:parent] && ![strip isDescendantOfView:board]);
            CHECK(!CGRectIntersectsRect(board.frame, [strip convertRect:strip.bounds toView:parent]));
            CHECK(!strip.userInteractionEnabled);
            UILabel *score = (UILabel *)strip.subviews.firstObject;
            CHECK([score.text isEqual:label] && [score.textColor isEqual:UIColor.whiteColor]);
            CHECK(CGRectContainsRect(strip.bounds, score.frame));
        }
    }
    for (int grade = 0; grade < Q_COUNT; ++grade) {
        UIView *badge = CHGradeBadge(grade, 18);
        for (int square : {0, 7, 56, 63, 28}) {
            CHPlaceBadge(badge, board, square, NO);
            CHECK(CGRectContainsRect(board.bounds, badge.frame));
            CHPlaceBadge(badge, board, square, YES);
            CHECK(CGRectContainsRect(board.bounds, badge.frame));
        }
        CHECK(!badge.userInteractionEnabled && [badge.accessibilityLabel isEqual:qName(grade)]);
        [badge removeFromSuperview];
    }
    CHRemoveSingleOverlay(strip);
    CHECK(parent.subviews.count == 1 && parent.subviews.firstObject == board);
    CHECK([board hitTest:CGPointMake(160,160) withEvent:nil] == board);
    [parent removeFromSuperview];

    // Verify a real UIKit surface, including the unsupported-canvas fallback.
    // Whether the compositor omits it still needs a device screenshot.
    UIView *host = [[UIView alloc] initWithFrame:CGRectMake(0,0,320,460)];
    [self.window.rootViewController.view addSubview:host];
    UIView *underneath = [[UIView alloc] initWithFrame:host.bounds];
    [host addSubview:underneath];
    CHSetCapturePrivacy(YES);
    UIView *content = CHOverlayContent(host, CHOverlaySlot::Banner);
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = CGRectMake(50,90,120,40);
    [content addSubview:button];
    [host layoutIfNeeded];
    CHECK(CHOverlayContent(host, CHOverlaySlot::Banner) == content);
    CHECK(underneath.superview == host && content.window == self.window);
    CHECK([host hitTest:CGPointMake(60,100) withEvent:nil] == button);
    CHECK([host hitTest:CGPointMake(40,40) withEvent:nil] == underneath);
    UITextField *secure = nil;
    for (UIView *v=content.superview; v!=nil && v!=host; v=v.superview) {
        if ([v isKindOfClass:UITextField.class]) secure=(UITextField *)v;
    }
    CHECK(secure ? (secure.secureTextEntry && !secure.canBecomeFirstResponder) : CHCaptureUnavailable());
    CHSetCapturePrivacy(NO);
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.03]];
    CHECK(!secure.superview && !CHCaptureUnavailable());
    CHECK([host hitTest:CGPointMake(60,100) withEvent:nil] == button);
    CHECK([host hitTest:CGPointMake(40,40) withEvent:nil] == underneath);
    CHRemoveSingleOverlay(button);
    CHECK(host.subviews.count == 1 && host.subviews.firstObject == underneath);
    [host removeFromSuperview];
}
- (void)controls:(TestBoard *)board {
    CHPlayerClock *reader = [CHPlayerClock new];
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == 600);
    CHECK([reader readBoard:board player:1 flipped:NO side:ClockSide::Auto] == 930);
    self.bottom.text = @"٠:٠٧٫٢";
    CHECK(fabs([reader readBoard:board player:1 flipped:YES side:ClockSide::Auto] - 7.2) < 0.0001);
    self.bottom.hidden = YES;
    CHECK([reader readBoard:board player:1 flipped:YES side:ClockSide::Auto] == NoClock);
    self.bottom.hidden = NO;
    self.bottom.text = @"10:00";
    CHECK([reader readBoard:board player:0 flipped:YES side:ClockSide::Below] == 600);
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Off] == NoClock);
    self.bottom.text = @"９ ∶ ０１";
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == 541);
    self.bottom.text = @"9.5";
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == 9.5);
    self.bottom.hidden = YES;
    auto timer = [[UIView alloc] initWithFrame:self.bottom.frame];
    timer.accessibilityIdentifier = @"PlayerClock";
    [self.window.rootViewController.view addSubview:timer];
    // Install digits in reverse view order, with unrelated numbers elsewhere.
    NSArray *parts = @[@"1", @":", @"32", @".4"];
    for (int i = 3; i >= 0; --i) {
        UILabel *part = [[UILabel alloc] initWithFrame:CGRectMake(20*i, 1, 19, 26)];
        part.text = parts[i];
        [timer addSubview:part];
    }
    CHECK(fabs([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] - 92.4) < .001);
    ((UILabel *)timer.subviews.lastObject).text = @"0";
    CHECK(fabs([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] - 32.4) < .001);
    for (UIView *part in timer.subviews.copy) [part removeFromSuperview];
    timer.accessibilityValue = @"2 minutes, 5 seconds";
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == 125);
    timer.accessibilityIdentifier = @"Schachuhr";
    timer.accessibilityValue = @"0\u202fMin. 18,5\u00a0Sek.";
    CHECK([reader readBoard:board player:1 flipped:YES side:ClockSide::Auto] == 18.5);
    timer.accessibilityValue = @"1 Minute und 18 Sekunden";
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == 78);
    timer.accessibilityValue = nil;
    CATextLayer *layer = [CATextLayer layer];
    layer.frame = timer.bounds;
    layer.string = [[NSAttributedString alloc] initWithString:@"0:08,2"];
    [timer.layer addSublayer:layer];
    CHECK(fabs([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] - 8.2) < .001);
    [layer removeFromSuperlayer];
    // A named wrapper can have a delayed spoken value. Prefer its visible digits.
    timer.accessibilityValue = @"2 minutes, 5 seconds";
    UILabel *digits = [[UILabel alloc] initWithFrame:timer.bounds];
    digits.text = @"0:38";
    [timer addSubview:digits];
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == 38);
    [timer removeFromSuperview];

    // A custom-drawn timer may be represented by an accessibility element
    // inside a larger view. The container's center is on the wrong side here.
    self.top.hidden = YES;
    UIView *owner = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 350, 470)];
    [self.window.rootViewController.view addSubview:owner];
    auto makeTimer = ^(NSString *value) {
        UIAccessibilityElement *item = [[UIAccessibilityElement alloc] initWithAccessibilityContainer:owner];
        item.accessibilityLabel = @"Your time remaining";
        item.accessibilityValue = value;
        item.accessibilityFrameInContainerSpace = self.bottom.frame;
        return item;
    };
    UIAccessibilityElement *item = makeTimer(@"2 minutes, 5 seconds");
    owner.accessibilityElements = @[item];
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == 125);
    item.accessibilityLabel = @"Deine Restzeit";
    item.accessibilityValue = @"0 Minuten und 18\u202fSekunden";
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == 18);
    item.accessibilityValue = @"0:06.1";
    CHECK(fabs([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] - 6.1) < .001);
    item = makeTimer(@"0:04");
    owner.accessibilityElements = @[item];
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == 4);
    item.accessibilityFrameInContainerSpace = self.top.frame;
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == NoClock);
    CHECK([reader readBoard:board player:1 flipped:NO side:ClockSide::Auto] == 4);
    owner.accessibilityElementsHidden = YES;
    CHECK([reader readBoard:board player:1 flipped:NO side:ClockSide::Auto] == NoClock);
    [owner removeFromSuperview];

    // A generic accessibility value must be paired or explicitly selected.
    auto single = [[UIView alloc] initWithFrame:self.bottom.frame];
    single.isAccessibilityElement = YES;
    single.accessibilityValue = @"0:17";
    [self.window.rootViewController.view addSubview:single];
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == NoClock);
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Below] == 17);
    single.accessibilityLabel = @"Time left";
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == 17);
    [single removeFromSuperview];
    self.top.hidden = NO;
    self.bottom.hidden = NO;
    self.bottom.text = @"10:00";
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == 600);
    self.bottom.text = @"Rating 1500";
    CHECK([reader readBoard:board player:0 flipped:NO side:ClockSide::Auto] == NoClock);
    self.bottom.text = @"10:00";

    CHAutoPlayer *player = board.player;
    [player menuOpened];
    checkMotion(player, self.bottom);
    player.options.enabled = YES;
    player.options.alternateEnabled = player.options.jitterEnabled = NO;
    player.options.hurrySeconds = 5;
    player.options.requireClock = NO;
    player.options.hideOpeningHints = NO;
    player.options.pace = Pace::Fixed;
    player.options.openingMoves = 0;
    player.options.fixedDelay = 0;
    [player menuClosed];
}
- (void)report:(NSString *)engineError {
    NSString *status = [NSString stringWithFormat:@"%d scenarios passed", int(Total)];
#if CH_ENGINE_TEST
    status = [status stringByAppendingString:@"\nStockfish and Maia opening, clock and prediction checks passed"];
#endif
    if (failures.count) status = [failures componentsJoinedByString:@"\n"];
    if (engineError) status = [NSString stringWithFormat:@"%@\nEngine test failed: %@", failures.count ? status : @"", engineError];
    if (!failures.count && !engineError) status = [status stringByAppendingString:@"\nPASS"];
    [status writeToFile:document(@"result") atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
- (void)run:(Scenario)test {
    currentScenario = int(test);
    if (test == Total) {
#if CH_ENGINE_TEST
        RunEngineGame(self.window.rootViewController.view, self.bottom, ^(NSString *error) { [self report:error]; });
#else
        [self report:nil];
#endif
        return;
    }
    NSUInteger previousFailures = failures.count;
    CHAutoPlayer *player = [CHAutoPlayer new];
    CHAutoOptions *o = player.options;
    o.enabled = test != PlayOnce;
    o.clockSide = test == ClockOff || test == OffWithoutClock ? ClockSide::Off : ClockSide::Auto;
    o.requireClock = test == LateClock || test == MissingClock || test == BypassMissingClock ||
        test == OffWithoutClock || test == EstimatedClock || test == ManualDuringClockWait;
    o.hurrySeconds = test == Hurry ? 30 : 5;
    o.pace = Pace::Fixed;
    o.fixedDelay = (test == ClockDrop || test == ClockZero || test == Hurry) ? 120 :
        (test == Hold || test == Replaced || test == CorrectedFEN || test == EstimatedClock) ? .35 : 0;
    if (test >= ResumeDelay && test != ResumeGesture && test != ResumeAfterDelivery) o.fixedDelay = .75;
    o.forcedOnly = test == Forced || test == NotForced;
    o.openingMoves = test == WhiteOpening || test == BlackOpening || test == EarlyHandoff ||
        test == OnlyOneInOpening ? 5 : 0;
    o.hideOpeningHints = o.openingMoves > 0;
    o.alternateEnabled = o.jitterEnabled = NO;
    o.input = (test == DirectDrag || test == CoveredDrag) ? Input::Drag : test == TapOnly ? Input::Tap : Input::Automatic;
    self.top.text = test == WrongClockZero ? @"0:00" : @"15:30";
    self.bottom.text = test == ClockZero || test == ClockOff ? @"0:00" : test == Hurry ? @"0:20" : @"10:00";
    self.bottom.hidden = o.requireClock && test != EstimatedClock;
    auto board = [[TestBoard alloc] initWithFrame:CGRectMake(12, 110, 320, 320)];
    board.contacts = [NSMutableArray array];
    board.clockLabel = self.bottom;
    board.test = test;
    board.player = player;
    board.playerColor = board.flipped = gridTest(test) || test == Stuck || test == BlackOpening || test == SicilianBook ||
        test == HeldForTurn || test == ReleasedBeforeTurn || test == EquivalentEP;
    [self.window.rootViewController.view addSubview:board];
    __weak TestBoard *weakBoard = board;
    player.validBoard = ^BOOL(UIView *candidate, NSInteger color, BOOL flipped, NSString *fen) {
        if (test == LateReady && NSProcessInfo.processInfo.systemUptime - weakBoard.turnStarted < .18) return NO;
        return candidate == weakBoard && weakBoard.flipped == flipped && color == weakBoard.playerColor && fen.length > 10;
    };
    player.trace = ^(NSString *text) { NSLog(@"%d game %@", test, text); };
    __block int polls = 0;
    TransientSquare *square = nil;
    if (test == DetachedSource || test == DetachedDestination || test == DetachedUnverified) {
        square = [[TransientSquare alloc] initWithFrame:CGRectMake(160, test == DetachedDestination ? 160 : 240, 40, 40)];
        [board addSubview:square];
    }
    player.refreshPosition = ^BOOL{
        ++polls;
        if (test == ReattachAtPoll && polls == 1) {
            UIView *container = weakBoard.superview;
            [weakBoard removeFromSuperview];
            later(145, ^{
                [container addSubview:weakBoard];
                [weakBoard observe:weakBoard.position];
            });
            return NO;
        }
        if (square.cancelled && test != DetachedUnverified) [weakBoard observe:weakBoard.position];
        if (test == Preflight || (test == ConfirmBeforeRetry && weakBoard.releases == 2)) [weakBoard observe:e4];
        if (weakBoard.releases == 1 && (test == VerifiedShift || test == ShiftThenChange))
            [weakBoard observe:test == VerifiedShift ? weakBoard.position : e4];
        if (test == Transient) return polls > 2;
        if (test == Unsettled || (test == BusyRetry && weakBoard.releases == 2)) return NO;
        return YES;
    };
    NSString *position = board.playerColor || test == WrongTurn ? e4 : start;
    if (test == CountersAtSelection) position = [start substringToIndex:start.length - 4];
    if (test == Promote || test == UnclearPromotion || test == LatePromotion) position = promotion;
    if (gridTest(test)) position = blackPawn;
    if (test == Forced) position = forced;
    if (test == Takeback) {
        [board observe:@"rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2"];
        position = e5;
    }
    if (test == HeldForTurn || test == ReleasedBeforeTurn) {
        [board observe:start];
        auto finger = [TestFinger new];
        finger.owner = board;
        finger.current = UITouchPhaseBegan;
        [player trackContact:finger];
        if (test == HeldForTurn) {
            finger.current = UITouchPhaseStationary;
            [board observe:position];
            CHECK(player.skipped);
        }
        finger.current = UITouchPhaseEnded;
        [player trackContact:finger];
    }
    board.position = position;
    board.turnStarted = NSProcessInfo.processInfo.systemUptime;
    if (test == SlidingBoard) {
        CABasicAnimation *slide = [CABasicAnimation animationWithKeyPath:@"position.y"];
        slide.fromValue = @(board.center.y + 75);
        slide.toValue = @(board.center.y);
        slide.duration = .25;
        [board.layer addAnimation:slide forKey:@"openingSlide"];
    }
    [board observe:position];
    if (test == Syncing) [player waitForBoardSync:board];
    if (test == Normal) [self controls:board];
    if (test == Menu || test == Skip || test == PlayOnce || test == Resume ||
        test == OnlyOneInOpening || test == MissedTurn || test == BypassMissingClock) [player menuOpened];
    if (test == ManualBeforeOffer) [player manualTouch:board];

    NSString *candidate = board.playerColor ? @"e7e5" : @"e2e4";
    if (test == Promote || test == UnclearPromotion || test == LatePromotion) candidate = @"g7g8n";
    if (gridTest(test)) candidate = @[@"a2a1q", @"a2a1r", @"a2a1b", @"a2a1n"][test > GridKnight ? 0 : test - GridQueen];
    if (test == Illegal) candidate = @"e2e6";
    if (test == Takeback) candidate = @"g1f3";
    UIView *cover = (test == Covered || test == CoveredAfterSelection)
        ? [[UIView alloc] initWithFrame:board.frame] : nil;
    if (test == CoveredDestination || test == CoveredDrag || test == CoveredPlace)
        cover = [[UIView alloc] initWithFrame:[board convertRect:CGRectMake(160, 160, 40, 40) toView:board.superview]];
    board.cover = cover;
    if (test == Covered || test == CoveredDestination) [self.window.rootViewController.view addSubview:cover];
    if (test == ResumeSearch) [player resignActive];
    if (test == ReattachBeforeOffer || test == ReattachNoPoll || test == ReattachChanged) {
        [board removeFromSuperview];
        later(145, ^{
            CHECK(!board.contacts.count);
            [self.window.rootViewController.view addSubview:board];
            [player observe:test == ReattachChanged ? e4 : position board:board player:0 flipped:NO
                      fresh:test != ReattachNoPoll];
        });
    }
    if (test == LondonBook || test == SicilianBook) {
        [player menuOpened];
        o.repertoire = @{@"White":@"london", @"e4":@"sicilian", @"d4":@"slav"};
        o.alternateEnabled = YES;
        o.alternatePercent = 100;
        o.enabled = NO;
        CHECK(![player offerOpening:position board:board]);
        o.enabled = YES;
        o.openingMoves = 5;
        CHECK(![player offerOpening:position board:board]);
        o.openingMoves = 0;
        CHECK([player offerOpening:position board:board]);
        [player offer:candidate alternative:candidate fen:position board:board choices:Choices{}];
        CHECK([player.bookMove isEqual:(test == LondonBook ? @"d2d4" : @"c7c5")]);
        CHECK(!board.contacts.count);
        [player menuClosed];
    } else [player offer:candidate alternative:nil fen:position board:board choices:Choices{}];
    if (test >= ResumeDelay && test != ResumeGesture && test != ResumeAfterDelivery) {
        if (test == ResumeManual) [player manualTouch:board];
        [player resignActive];
        if (test == ResumeDisabled) o.enabled = NO;
        later(240, ^{
            CHECK(!board.contacts.count);
            [player becomeActive];
        });
        later(550, ^{
            CHECK(!board.contacts.count);
            [player observe:test == ResumeChanged ? e4 : position board:board player:0 flipped:NO fresh:test != ResumeStale];
        });
    }
    if (test == ResumeGesture || test == ResumeAfterDelivery) {
        later(480, ^{
            CHECK(board.releases == (test == ResumeGesture ? 1 : 2));
            [player becomeActive];
            [board observe:position];
        });
        later(1500, ^{ [board observe:test == ResumeGesture ? position : e4]; });
    }
    if (test == Transient) CHECK(!board.contacts.count && polls == 1);
    if (test == LateClock || test == MissingClock || test == ManualDuringClockWait)
        CHECK(!board.contacts.count && [player.status isEqual:@"Waiting for your clock"]);
    if (test == BypassMissingClock) { [player requestOnce]; [player menuClosed]; }
    if (test == ManualDuringClockWait) [player manualTouch:board];
    if (test == LateClock || test == ManualDuringClockWait) later(120, ^{
        CHECK(!board.contacts.count);
        self.bottom.hidden = NO;
    });
    if (test == EstimatedClock) {
        self.bottom.hidden = YES;
        CHECK([player.clockText containsString:@"last reading"]);
    }

    if (test == Hold) [player manualTouch:board];
    if (test == Skip) { [player toggleSkip]; [player menuClosed]; }
    if (test == Resume) {
        [player toggleSkip];
        CHECK(player.skipped);
        [player toggleSkip];
        CHECK(!player.skipped && !board.contacts.count);
        [player menuClosed];
    }
    if (test == PlayOnce) { CHECK(player.canPlayOnce); [player requestOnce]; [player menuClosed]; }
    if (test == MissedTurn) {
        [player requestOnce];
        [board observe:e4];
        [player menuClosed];
    }
    if (test == OnlyOneInOpening) {
        CHECK(player.inOpening && player.canPlayOnce && player.hidingHints);
        [player requestOnce];
        [player menuClosed];
    }
    if (test == EarlyHandoff) {
        CHECK(player.inOpening && player.hidingHints && player.canTakeOver && !board.contacts.count);
        [player takeOver];
        CHECK(!player.inOpening && !player.hidingHints && o.openingMoves == 5);
    }
    if (test == CorrectedFEN) {
        [board observe:[position stringByReplacingOccurrencesOfString:@"KQkq" withString:@"-"]];
        [player offer:candidate alternative:nil fen:position board:board choices:Choices{}];
    }
    if (test == ClockDrop) {
        later(130, ^{
            CHECK(!board.contacts.count);
            self.bottom.text = @"0:03.5";
        });
    }
    if (test == Replaced) [board removeFromSuperview];
    CHLauncherWindow *launcher = nil;
    if (test == LauncherDrag) {
        launcher = [[CHLauncherWindow alloc] initWithFrame:self.window.bounds];
        launcher.rootViewController = [UIViewController new];
        launcher.windowLevel = UIWindowLevelAlert + 2;
        launcher.hidden = NO;
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.frame = CGRectMake(164, 354, 56, 32);
        [launcher installButton:button];
        [launcher showPremove:@"Qxf6" opacity:0];
        UIView *caption = button.superview.subviews.lastObject;
        CHECK([caption isKindOfClass:UILabel.class] && caption.alpha == 0);
        CHECK([launcher hitTest:button.center withEvent:nil] == button);
        [launcher showPremove:@"Qxf6" opacity:.25];
        CHECK(caption.alpha == .25 && !caption.userInteractionEnabled);
        CHECK([launcher hitTest:CGPointMake(192, 394) withEvent:nil] == nil);
        CHECK(!launcher.canBecomeKeyWindow && !launcher.isKeyWindow);
        CHECK([launcher hitTest:button.center withEvent:nil] == button);
        CHECK(![launcher hitTest:CGPointMake(30, 120) withEvent:nil]);
        __block int toggles = 0;
        launcher.onHold = ^{ ++toggles; };
        auto press = [TestHold new];
        press.point = button.center;
        press.phase = UIGestureRecognizerStateBegan;
        [launcher press:press];
        press.phase = UIGestureRecognizerStateChanged;
        press.point = CGPointMake(192, 290);
        [launcher press:press];
        press.phase = UIGestureRecognizerStateEnded;
        [launcher press:press];
        CHECK(!toggles && CGPointEqualToPoint(button.center, press.point));
        CHECK([self.window hitTest:button.center withEvent:nil] == board);
        press.phase = UIGestureRecognizerStateBegan;
        [launcher press:press];
        press.phase = UIGestureRecognizerStateEnded;
        [launcher press:press];
        CHECK(toggles == 1);
    }
    if (test == BlackOpening || test == WhiteOpening) {
        CHECK(!board.contacts.count && player.completed == 0 && player.hidingHints);
        board.position = [position stringByReplacingOccurrencesOfString:@"0 1" withString:@"0 6"];
        [board observe:board.position];
        CHECK(player.completed == 5 && !player.inOpening && !player.hidingHints);
        [player offer:candidate alternative:nil fen:board.position board:board choices:Choices{}];
    }
    int delay = 800;
    if (test >= ResumeDelay) delay = 2200;
    if (square || test == LatePromotion || test == UnclearPromotion || test == IncompleteGrid) delay = 2400;
    if (test == TemporaryLayout || test == VerifiedShift || test == ShiftThenChange) delay = 1500;
    if (test >= SlidingBoard && test <= ReattachAtPoll) delay = 1200;
    if (test == MovedBoard) delay = 2400;
    if (test == Delayed || test == ConfirmBeforeRetry || test == TapOnly || test == NoEvidence ||
        test == BusyRetry || test == LateDuringRetry) delay = 2200;
    if (test == Unsettled) delay = 1600;
    if (test == ClockDrop || test == LateClock || test == EstimatedClock) delay = 1400;
    if (test == Stuck) {
        delay = 3200;
        later(2300, ^{
            CHECK(board.releases == 3 && board.moves == 8 && player.lastMove.length);
            CHECK(player.prefersDrag);
            // Same game, next black turn. The first gesture should be a drag.
            [board.contacts removeAllObjects];
            board.position = [position stringByReplacingOccurrencesOfString:@"0 1" withString:@"0 2"];
            [board observe:board.position];
            [player offer:candidate alternative:nil fen:board.position board:board choices:Choices{}];
        });
    }
    later(delay, ^{
        switch (test) {
            case Stuck:
                CHECK(board.releases == 4 && board.moves == 16 && board.contacts.count == 1 && player.lastMove.length);
                [board observe:start];
                CHECK(!player.prefersDrag);
                break;
            case DirectDrag:
                CHECK(board.releases == 1 && board.moves == 8 && player.lastMove.length);
                break;
            case VerifiedShift:
                CHECK(board.contacts.count == 2 && board.releases == 2 && board.moves == 8 && player.lastMove.length);
                break;
            case ShiftThenChange:
                CHECK(board.contacts.count == 1 && board.releases == 1 && !board.moves && !player.lastMove);
                break;
            case DetachedSource: case DetachedDestination:
                CHECK(square.began == 1 && square.cancelled == 1);
                CHECK(board.releases == (test == DetachedDestination ? 2 : 1) && board.moves == 8);
                CHECK(player.prefersDrag && [player.lastMove containsString:@"Drag retry"]);
                break;
            case DetachedUnverified:
                CHECK(square.began == 1 && square.cancelled == 1);
                CHECK(!board.contacts.count && !player.lastMove && player.skipped);
                break;
            case ExternalAtSelection:
                CHECK(board.releases == 1 && board.contacts.count == 1 && !player.lastMove);
                break;
            case Delayed: case ConfirmBeforeRetry: case LateDuringRetry: {
                CHECK(board.releases == 2 && !player.prefersDrag && [player.lastMove hasPrefix:@"e2e4"]);
                CHECK(board.cancelled == (test == LateDuringRetry ? 1 : 0));
                NSArray<NSString *> *parts = [player.lastMove componentsSeparatedByString:@" · "];
                CHECK(parts.count >= 3 && fabs(parts[1].doubleValue - (board.lastRelease - board.turnStarted)) < .18);
                break;
            }
            case TapOnly: case NoEvidence: case UnclearPromotion: case IncompleteGrid: case BusyRetry:
                CHECK(board.releases == 2 && !board.moves && player.skipped && !player.lastMove);
                break;
            case Pause:
                CHECK(board.releases == 1 && !player.skipped && !board.moves);
                break;
            case ResumeDelay:
                CHECK(board.releases == 2 && player.lastMove.length);
                CHECK(board.lastRelease - board.turnStarted >= .74 && board.lastRelease - board.turnStarted < 1.3);
                break;
            case ResumeGesture:
                CHECK(board.releases == 2 && board.moves == 8 && player.lastMove.length);
                break;
            case ResumeAfterDelivery:
                CHECK(board.releases == 2 && !board.moves && !player.skipped);
                break;
            case ResumeChanged: case ResumeDisabled: case ResumeManual: case ResumeStale:
                CHECK(!board.contacts.count && (test != ResumeManual || player.skipped));
                break;
            case Rotate: case CoveredAfterSelection: case CorrectedDuringTouch: case ClockDuringTouch: case MovedBoard:
                CHECK(board.releases == 1 && player.skipped);
                break;
            case CancelTouch:
                CHECK(board.contacts.count == 1 && !board.releases && board.cancelled == 1);
                break;
            case CoveredDrag:
                CHECK(board.contacts.count == 1 && board.moves && !board.releases && board.cancelled == 1 && player.skipped);
                break;
            case CoveredPlace:
                CHECK(board.contacts.count == 2 && board.releases == 1 && board.cancelled == 1 && player.skipped);
                break;
            case Syncing:
                CHECK(!board.contacts.count && !player.canPlayOnce && [player.status containsString:@"confirm the turn"]);
                break;
            case Takeback:
                CHECK(!board.contacts.count && player.skipped && [player.status containsString:@"Takeback"]);
                break;
            case Skip: case Hold: case ClockZero: case Illegal: case Covered: case ManualBeforeOffer: case Unsettled:
            case ManualDuringClockWait: case CoveredDestination: case HeldForTurn:
                CHECK(!board.contacts.count && player.skipped);
                break;
            case Menu: case NotForced: case Replaced: case WrongTurn: case Preflight: case CorrectedFEN: case MissedTurn:
            case MissingClock: case ReattachNoPoll: case ReattachChanged:
                CHECK(!board.contacts.count);
                break;
            default:
                CHECK(board.releases == 2 && !board.moves && player.lastMove.length);
                if (test == PlayOnce) CHECK(!o.enabled);
                if (test == OnlyOneInOpening) CHECK(player.inOpening && player.completed == 1 && player.hidingHints);
                if (test == EarlyHandoff) {
                    [board observe:start];
                    CHECK(player.inOpening && player.hidingHints);
                }
                break;
        }
        if (previousFailures == failures.count) NSLog(@"Scenario %d PASS", test);
        launcher.hidden = YES;
        [player reset];
        self.bottom.hidden = NO;
        [board removeFromSuperview];
        [cover removeFromSuperview];
        [self run:Scenario(int(test)+1)];
    });
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(TestDelegate.class));
    }
}
