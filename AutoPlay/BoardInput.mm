#import "BoardInput.h"
#import "PromotionPicker.h"
#include <initializer_list>
#include "Position.h"
#include "../AutoPlaySequence.h"

@interface CHBoardTouch : UITouch
@property(nonatomic, strong) UIView *receiver;
@property(nonatomic, strong) UIWindow *boardWindow;
@property(nonatomic) CGPoint currentPoint;
@property(nonatomic) CGPoint previousPoint;
@property(nonatomic) NSTimeInterval eventTime;
@property(nonatomic) UITouchPhase currentPhase;
@end

@implementation CHBoardTouch
- (UITouchType)type { return UITouchTypeDirect; }
- (UIView *)view { return _receiver; }
- (UIWindow *)window { return _boardWindow; }
- (UITouchPhase)phase { return _currentPhase; }
- (NSTimeInterval)timestamp { return _eventTime; }
- (NSUInteger)tapCount { return 1; }
- (CGPoint)locationInView:(UIView *)view {
    return view ? [view convertPoint:_currentPoint fromView:_boardWindow] : _currentPoint;
}
- (CGPoint)previousLocationInView:(UIView *)view {
    return view ? [view convertPoint:_previousPoint fromView:_boardWindow] : _previousPoint;
}
- (CGPoint)preciseLocationInView:(UIView *)view { return [self locationInView:view]; }
- (CGPoint)precisePreviousLocationInView:(UIView *)view { return [self previousLocationInView:view]; }
@end

@interface CHBoardEvent : UIEvent
@property(nonatomic, strong) CHBoardTouch *contact;
- (BOOL)sendPhase:(UITouchPhase)phase at:(CGPoint)point;
@end

@implementation CHBoardEvent
- (UIEventType)type { return UIEventTypeTouches; }
- (NSTimeInterval)timestamp { return _contact.timestamp; }
- (NSSet<UITouch *> *)allTouches { return [NSSet setWithObject:_contact]; }
- (NSSet<UITouch *> *)touchesForView:(UIView *)view { return view == _contact.view ? self.allTouches : nil; }
- (NSSet<UITouch *> *)touchesForWindow:(UIWindow *)window { return window == _contact.window ? self.allTouches : nil; }
- (BOOL)sendPhase:(UITouchPhase)phase at:(CGPoint)point {
    _contact.previousPoint = phase == UITouchPhaseBegan ? point : _contact.currentPoint;
    _contact.currentPoint = point;
    _contact.currentPhase = phase;
    _contact.eventTime = NSProcessInfo.processInfo.systemUptime;
    UIView *target = _contact.receiver;
    @try {
        switch (phase) {
            case UITouchPhaseBegan: [target touchesBegan:self.allTouches withEvent:self]; break;
            case UITouchPhaseMoved: [target touchesMoved:self.allTouches withEvent:self]; break;
            case UITouchPhaseEnded: [target touchesEnded:self.allTouches withEvent:self]; break;
            case UITouchPhaseCancelled: [target touchesCancelled:self.allTouches withEvent:self]; break;
            default: return NO;
        }
        return YES;
    } @catch (NSException *exception) {
        NSLog(@"Auto Play touch failed (%@)", exception.name);
        return NO;
    }
}
@end

BOOL CHTapResultView(UIView *view, CGPoint point) {
    UIWindow *window=view.window;
    if (!window || view==window || [window hitTest:point withEvent:nil]!=view ||
        [view methodForSelector:@selector(touchesEnded:withEvent:)]==
        [UIView instanceMethodForSelector:@selector(touchesEnded:withEvent:)]) return NO;
    CHBoardEvent *event=[CHBoardEvent new];
    event.contact=[CHBoardTouch new];
    event.contact.receiver=view;
    event.contact.boardWindow=window;
    if (![event sendPhase:UITouchPhaseBegan at:point]) return NO;
    if (view.window!=window || [window hitTest:point withEvent:nil]!=view) {
        [event sendPhase:UITouchPhaseCancelled at:point];
        return YES; // A touch-down may already have dismissed this result.
    }
    return [event sendPhase:UITouchPhaseEnded at:point];
}

using AutoStep = AutoPlaySequence::Step;

@implementation CHBoardInput {
    AutoPlaySequence _sequence;
    __weak UIView *_board;
    __weak UIWindow *_window;
    autoplay::BoardFrame _frame;
    BOOL _layoutChanged;
    int _from, _to;
    BOOL _flipped;
    CHPromotionPicker *_promotion;
    double _settleUntil;
    BOOL _ended, _retrying;
    double _verifyAfter, _promotionUntil;
    CHBoardEvent *_contact;
}

- (instancetype)initWithBoard:(UIView *)board move:(NSString *)move
                       flipped:(BOOL)flipped input:(autoplay::Input)input {
    if ((self = [super init])) {
        if (!board.window || !move.length || !autoplay::validMove(move.UTF8String)) return nil;
        auto uci = move.UTF8String;
        _from = autoplay::square(uci[0], uci[1]);
        _to = autoplay::square(uci[2], uci[3]);
        _flipped = flipped;
        _sequence = AutoPlaySequence(input);
        _board = board;
        _window = board.window;
        _frame = CHBoardFrame(board);
        if (!_frame.usable()) return nil;
        if (move.length == 5) {
            CGRect rect = [board convertRect:board.bounds toView:_window];
            _promotion = [[CHPromotionPicker alloc] initWithWindow:_window boardFrame:rect
                                                             piece:[move characterAtIndex:4]];
            if (!_promotion) return nil;
        }
    }
    return self;
}

- (void)observeUnchanged {
    if (_sequence.step == AutoStep::Verify && NSProcessInfo.processInfo.systemUptime >= _verifyAfter)
        _sequence.observePosition(true);
}

- (BOOL)draggingPiece {
    return !_ended && _contact && _sequence.step == AutoStep::Drag;
}

- (void)cancel {
    _ended = YES;
    CHBoardEvent *event = _contact;
    _contact = nil;
    if (event) [event sendPhase:UITouchPhaseCancelled at:event.contact.currentPoint];
}

- (void)stop:(CHGestureResult)reason {
    if (_ended) return;
    if (reason == CHGestureStopped && _layoutChanged) reason = CHGestureLayout;
    [self cancel];
    if (_finished) _finished(reason);
}

- (BOOL)ready {
    UIView *board = _board;
    _layoutChanged = NO;
    if (_ended || !board.window || board.window != _window || !_canContinue || !_canContinue()) return NO;
    if (!CHBoardWindowReady(_window)) return NO;
    _layoutChanged = !_frame.aligned(CHBoardFrame(board));
    return !_layoutChanged;
}

- (CGPoint)point:(int)square {
    UIView *board = _board;
    CGRect b = board.bounds;
    int file = square % 8, rank = square / 8;
    CGFloat x = CGRectGetMinX(b) + ((_flipped ? 7 - file : file) + 0.5) * CGRectGetWidth(b) / 8;
    CGFloat y = CGRectGetMinY(b) + ((_flipped ? rank : 7 - rank) + 0.5) * CGRectGetHeight(b) / 8;
    return [board convertPoint:CGPointMake(x, y) toView:_window];
}

- (BOOL)destinationOpen {
    UIView *target = [_window hitTest:[self point:_to] withEvent:nil];
    return target && ([target isDescendantOfView:_board] || target == _contact.contact.receiver);
}

// A board may commit synchronously on contact, on release, or later in a
// position update. Keep the latest actual delivery time, without counting
// a selection or the start of a retry as a completed drag.
- (void)reachedDestination {
    _deliveredAt = NSProcessInfo.processInfo.systemUptime;
    if (_retrying) _retried = YES;
}

- (BOOL)choosePiece:(UIView *)view {
    if ([view isKindOfClass:UIControl.class]) {
        UIControl *control = (UIControl *)view;
        for (UIControlEvents event : {UIControlEventTouchUpInside, UIControlEventPrimaryActionTriggered}) {
            if (!(control.allControlEvents & event)) continue;
            [control sendActionsForControlEvents:event];
            return YES;
        }
    }
    if ([view accessibilityActivate]) return YES;
    if (_ended || ![self ready] || [_promotion choice] != view) return NO;
    // Some pickers draw four non-interactive images and handle the tap on
    // their common parent. Only address the already verified cell.
    CGPoint point = [view convertPoint:CGPointMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds))
                              toView:_window];
    UIView *receiver = [_window hitTest:point withEvent:nil];
    if (!receiver || receiver == _board || receiver == _window) return NO;
    CHBoardEvent *event = [CHBoardEvent new];
    event.contact = [CHBoardTouch new];
    event.contact.receiver = receiver;
    event.contact.boardWindow = _window;
    _contact = event;
    if (![event sendPhase:UITouchPhaseBegan at:point]) return NO;
    if (_ended) return YES;
    if (![self ready] || [_window hitTest:point withEvent:nil] != receiver) return NO;
    _contact = nil;
    return [event sendPhase:UITouchPhaseEnded at:point];
}

- (void)start {
    [self performStep];
}

- (BOOL)refreshPremove {
    if ((!_refreshPosition || _refreshPosition()) && [self ready]) return YES;
    [self stop:CHGestureStopped];
    return NO;
}

- (void)performStep {
    if (_ended) return;
    if (![self ready]) {
        // Between touches a short layout pass can temporarily hide the board.
        // Never hold a live contact or use a stale target through that pass.
        double now = NSProcessInfo.processInfo.systemUptime;
        if (!_settleUntil) _settleUntil = now + .45;
        if (!_ended && !_contact && _board.window == _window && now < _settleUntil)
            [self queueStepAfter:60];
        else [self stop:CHGestureStopped];
        return;
    }
    // Recheck the position between selection and placement as well as
    // after a relayout. Never wait here with an active touch.
    if ((_settleUntil || _sequence.step == AutoStep::Place) && _refreshPosition &&
        !_refreshPosition()) {
        if (_ended) return;
        const double time = NSProcessInfo.processInfo.systemUptime;
        if (!_settleUntil) _settleUntil = time + .35;
        if (!_premoveSent && !_contact && time < _settleUntil) [self queueStepAfter:50];
        else [self stop:CHGestureStopped];
        return;
    }
    if ((_settleUntil || _sequence.step == AutoStep::Place) && ![self ready]) { [self stop:CHGestureStopped]; return; }
    _settleUntil = 0;
    if (_sequence.step == AutoStep::Verify) {
        // Ask for one last reading before a retry. The callback may confirm a
        // delayed move, rotate the board or invalidate this entire sequence.
        if (_refreshPosition && !_refreshPosition()) { [self stop:CHGestureUnconfirmed]; return; }
        if (![self ready]) { [self stop:CHGestureStopped]; return; }
        _sequence.verificationExpired();
        if (_sequence.step == AutoStep::Stop) { [self stop:CHGestureUnconfirmed]; return; }
        _retrying = YES;
    }
    if (_sequence.step == AutoStep::Promote) {
        UIView *control = [_promotion choice];
        if (!control) {
            if (NSProcessInfo.processInfo.systemUptime < _promotionUntil) [self queueStepAfter:130];
            else [self stop:CHGesturePromotion];
            return;
        }
        [self reachedDestination];
        if (![self choosePiece:control]) { [self stop:CHGesturePromotion]; return; }
        if (!_ended) [self gestureEnded];
        return;
    }

    // Avoid selecting a piece when a partial overlay already blocks the drop.
    if (_sequence.step != AutoStep::Place && ![self destinationOpen]) { [self stop:CHGestureCovered]; return; }
    CGPoint point = [self point:_sequence.step == AutoStep::Place ? _to : _from];
    UIView *target = [_window hitTest:point withEvent:nil];
    if (!target || ![target isDescendantOfView:_board]) { [self stop:CHGestureCovered]; return; }
    CHBoardEvent *event = [CHBoardEvent new];
    event.contact = [CHBoardTouch new];
    event.contact.receiver = target;
    event.contact.boardWindow = _window;
    _contact = event;
    if (_sequence.step == AutoStep::Place) [self reachedDestination];
    if (![event sendPhase:UITouchPhaseBegan at:point]) { [self stop:CHGestureFailed]; return; }
    if (!_ended) [self continueContact:_sequence.step == AutoStep::Drag ? autoplay::GestureTiming::DragSteps : 0];
}

- (void)continueContact:(int)remaining {
    int delay = _sequence.step == AutoStep::Drag ?
        (remaining == autoplay::GestureTiming::DragSteps ? _timing.dragStartMs : _timing.dragStepMs) : _timing.tapMs;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        CHBoardEvent *event = _contact;
        if (!event || ![self ready]) {
            [self stop:CHGestureStopped];
            return;
        }
        if (event.contact.receiver.window != _window) {
            if (event.contact.receiver.window || !_sequence.tapViewReplaced()) {
                [self stop:CHGestureStopped];
                return;
            }
            _contact = nil;
            [event sendPhase:UITouchPhaseCancelled at:event.contact.currentPoint];
            if (!_ended) [self awaitConfirmation];
            return;
        }
        // A sheet or alert can cover the board after touchesBegan. Cancel
        // rather than releasing through it, including during a continuous drag.
        if (![self destinationOpen]) { [self stop:CHGestureCovered]; return; }
        // The opponent can move while a gesture is in flight.
        if (_premoveSent && remaining <= 1 && _sequence.step != AutoStep::Select &&
            ![self refreshPremove]) return;
        CGPoint point = event.contact.currentPoint;
        if (remaining > 0) {
            CGPoint end = [self point:_to];
            point.x += (end.x - point.x) / remaining;
            point.y += (end.y - point.y) / remaining;
            if (remaining == 1) [self reachedDestination];
            if (![event sendPhase:UITouchPhaseMoved at:point]) { [self stop:CHGestureFailed]; return; }
            if (!_ended) [self continueContact:remaining - 1];
            return;
        }
        if (_sequence.step == AutoStep::Place || _sequence.step == AutoStep::Drag) [self reachedDestination];
        _contact = nil; // touchesEnded may synchronously advance the position.
        if (![event sendPhase:UITouchPhaseEnded at:point]) { [self stop:CHGestureFailed]; return; }
        if (!_ended) [self gestureEnded];
    });
}

- (void)gestureEnded {
    _sequence.gestureEnded(_promotion != nil);
    if (_sequence.step == AutoStep::Verify) {
        if (_premoveSent) {
            _ended = YES;
            _premoveSent();
        } else [self awaitConfirmation];
        return;
    }
    if (_sequence.step == AutoStep::Promote) {
        // A system sheet can take longer to appear than an inline picker.
        _promotionUntil = NSProcessInfo.processInfo.systemUptime + 1.5;
        [self queueStepAfter:120];
        return;
    }
    [self queueStepAfter:_timing.nextTapMs];
}

- (void)awaitConfirmation {
    // Ignore an animation's first frame and allow two 500 ms board polls.
    _verifyAfter = NSProcessInfo.processInfo.systemUptime + 0.1;
    if (_awaitingBoard) _awaitingBoard();
    [self queueStepAfter:1150];
}

- (void)queueStepAfter:(int)delay {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        [self performStep];
    });
}
@end
