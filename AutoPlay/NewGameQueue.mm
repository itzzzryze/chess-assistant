#import "NewGameQueue.h"
#include <initializer_list>

// The iPhone standard game-over nib wires this outlet to the same button
// for a finished game and for an abort. No dependency on translated titles.
@protocol CHResultActions
- (UIControl *)createNewGameButton;
@end

namespace {
NSString *compact(NSString *text) {
    if (!text.length || text.length > 80) return nil;
    return [[text.lowercaseString componentsSeparatedByCharactersInSet:
             NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}

NSString *timeControl(NSString *text) {
    if (![text hasPrefix:@"ne"] || text.length > 40) return nil;
    static NSRegularExpression *pattern = [NSRegularExpression regularExpressionWithPattern:
        @"^(?:neue(?:partie|s(?:spiel)?)?|new(?:game)?)[(:-]?([0-9]{1,3}(?::[0-5][0-9])?(?:[+|][0-9]{1,3}|min(?:uten|utes)?\\.?|m|s|sec|sek\\.?)?)\\)?$"
        options:0 error:nil];
    NSTextCheckingResult *match = [pattern firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    return match ? [text substringWithRange:[match rangeAtIndex:1]] : nil;
}

NSString *title(UIView *v) {
    if ([v isKindOfClass:UILabel.class]) return ((UILabel *)v).text;
    if ([v isKindOfClass:UIButton.class]) {
        UIButton *b = (UIButton *)v;
        return b.currentTitle ?: b.currentAttributedTitle.string ?: b.configuration.title ?:
               b.configuration.attributedTitle.string ?: b.accessibilityLabel;
    }
    return v.accessibilityLabel;
}

UIView *buttonFor(UIView *view) {
    for (UIView *v = view; v; v = v.superview) {
        if ([v isKindOfClass:UIControl.class]) return v;
        if (v.isAccessibilityElement && (v.accessibilityTraits & UIAccessibilityTraitButton)) return v;
    }
    return nil;
}

BOOL actionable(UIView *button, UIWindow *window) {
    if (!button || button.window != window || !button.userInteractionEnabled || CGRectIsEmpty(button.bounds) ||
        (button.accessibilityTraits & UIAccessibilityTraitNotEnabled)) return NO;
    if ([button isKindOfClass:UIControl.class] && !((UIControl *)button).enabled) return NO;
    CGPoint p = [button convertPoint:CGPointMake(CGRectGetMidX(button.bounds), CGRectGetMidY(button.bounds))
                             toView:window];
    if (![[window hitTest:p withEvent:nil] isDescendantOfView:button]) return NO;
    for (UIWindow *other in window.windowScene.windows) {
        if (other == window || other.hidden || other.alpha < .05 ||
            (other.windowLevel <= window.windowLevel && !other.isKeyWindow)) continue;
        if ([other hitTest:[other convertPoint:p fromWindow:window] withEvent:nil]) return NO;
    }
    return YES;
}

UIControl *nativeButton(UIView *dialog) {
    if ([dialog respondsToSelector:@selector(createNewGameButton)]) {
        UIControl *button = [(id<CHResultActions>)dialog createNewGameButton];
        if ([button isKindOfClass:UIControl.class] && [button isDescendantOfView:dialog]) return button;
    }
    // Some releases expose the storyboard action but no outlet getter.
    NSMutableArray *stack = [NSMutableArray arrayWithObject:dialog];
    while (stack.count) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        [stack addObjectsFromArray:v.subviews];
        if (![v isKindOfClass:UIControl.class]) continue;
        UIControl *button = (UIControl *)v;
        for (UIControlEvents event : {UIControlEventTouchUpInside, UIControlEventPrimaryActionTriggered})
            if ([[button actionsForTarget:dialog forControlEvent:event] containsObject:@"newGame:"]) return button;
    }
    return nil;
}

// Prefer the app's result view. Fall back to the visible action pair or a
// full-width timed button beneath an explicit cancellation heading.
UIView *resultButton(UIView *root, UIWindow *window, BOOL allowFallback, NSString **time, UIView **native) {
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:root];
    UIView *found = nil;
    NSString *control = nil;
    NSMutableArray<NSValue *> *rematches = [NSMutableArray array];
    CGFloat headingY = CGFLOAT_MAX;
    CGRect aborted = CGRectNull;
    BOOL ambiguous = NO;
    Class resultClass = NSClassFromString(@"CHStandardGameOverView");
    int visited = 0;
    while (stack.count) {
        if (++visited > 6000) return nil;
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if (v.hidden || v.alpha < .05) continue;
        if (resultClass && [v isKindOfClass:resultClass]) {
            UIControl *button = nativeButton(v);
            if (button) {
                if (!actionable(button, window)) return nil;
                *native = v;
                *time = timeControl(compact(title(button))) ?: @"";
                return button;
            }
        }
        [stack addObjectsFromArray:v.subviews];
        if (!allowFallback || (![v isKindOfClass:UILabel.class] && ![v isKindOfClass:UIControl.class] &&
              !(v.isAccessibilityElement && (v.accessibilityTraits &
                (UIAccessibilityTraitButton | UIAccessibilityTraitStaticText))))) continue;
        NSString *text = [compact(title(v)) stringByTrimmingCharactersInSet:NSCharacterSet.punctuationCharacterSet];
        if (!text.length) continue;
        BOOL rematch = [text isEqual:@"revanche"] || [text isEqual:@"rematch"];
        BOOL cancelled = [@[@"spielabgebrochen", @"partieabgebrochen", @"gameaborted", @"gamecancelled",
                            @"gamecanceled", @"aborted"] containsObject:text];
        BOOL heading = [@[@"partie-analyse", @"partieanalyse", @"gamereview", @"weißgewinnt", @"weissgewinnt",
                          @"schwarzgewinnt", @"remis", @"whitewins", @"blackwins", @"draw", @"drawngame",
                          @"duhastgewonnen", @"duhastverloren", @"youwon", @"youwin", @"youlost"] containsObject:text];
        NSString *value = timeControl(text);
        if (!value && !heading && !rematch && !cancelled) continue;
        CGRect rect = [v convertRect:v.bounds toView:window];
        if (CGRectIsEmpty(rect) || !CGRectIntersectsRect(window.bounds, rect)) continue;
        if (heading) headingY = MIN(headingY, CGRectGetMidY(rect));
        if (cancelled) aborted = rect;
        if (rematch) [rematches addObject:[NSValue valueWithCGRect:rect]];
        if (value) {
            UIView *candidate = buttonFor(v);
            if (!candidate) continue;
            if (found && (found != candidate || ![control isEqual:value])) ambiguous = YES;
            found = candidate;
            control = value;
        }
    }
    if (ambiguous || !actionable(found, window)) return nil;
    CGRect rect = [found convertRect:found.bounds toView:window];
    *time = control;
    if (!CGRectIsNull(aborted) && CGRectGetMidY(aborted) < CGRectGetMinY(rect) &&
        CGRectGetMinY(rect) - CGRectGetMaxY(aborted) < 120 &&
        CGRectGetWidth(rect) >= MIN(240, CGRectGetWidth(window.bounds) * .55) &&
        CGRectGetMidX(aborted) >= CGRectGetMinX(rect) && CGRectGetMidX(aborted) <= CGRectGetMaxX(rect))
        return found;
    if (headingY >= CGRectGetMinY(rect)) return nil;
    for (NSValue *item in rematches) {
        CGRect other = item.CGRectValue;
        if (CGRectGetMaxX(other) <= CGRectGetMinX(rect) + 2 &&
            fabs(CGRectGetMidY(other) - CGRectGetMidY(rect)) < CGRectGetHeight(rect) * .6) return found;
    }
    return nil;
}

BOOL activate(UIView *button) {
    if ([button isKindOfClass:UIControl.class]) {
        UIControl *control = (UIControl *)button;
        for (UIControlEvents event : {UIControlEventTouchUpInside, UIControlEventPrimaryActionTriggered}) {
            if (control.allControlEvents & event) {
                [control sendActionsForControlEvents:event];
                return YES;
            }
        }
    }
    return [button accessibilityActivate];
}
} // namespace

@implementation CHNewGameQueue {
    __weak UIWindow *_window;
    __weak UIView *_target, *_handledDialog;
    NSString *_position, *_handledPosition, *_time;
    UIButton *_cancelButton;
    NSTimeInterval _due;
}
@synthesize resultView = _resultView;

- (void)setResultView:(UIView *)view {
    if (_resultView == view) return;
    [self cancel];
    _resultView = view;
    _handledDialog = nil;
    _handledPosition = nil;
}

- (void)observePosition:(NSString *)fen inWindow:(UIWindow *)window {
    if (!window || !fen.length) return;
    if (_window != window || ![_position isEqual:fen]) {
        if (!_handledDialog) [self cancel];
        _window = window;
        _position = [fen copy];
    }
}

- (void)cancel {
    [_cancelButton removeFromSuperview];
    _cancelButton = nil;
    _target = nil;
    _time = nil;
}

- (void)pollAt:(NSTimeInterval)now enabled:(BOOL)enabled {
    if (!enabled || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        [self cancel];
        return;
    }
    UIWindow *boardWindow = _resultView.window ?: _window;
    UIWindowScene *scene = boardWindow.windowScene;
    if (!scene && !boardWindow) {
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
            if (s.activationState != UISceneActivationStateForegroundActive ||
                ![s isKindOfClass:UIWindowScene.class]) continue;
            if (scene) return;
            scene = (UIWindowScene *)s;
        }
    }
    // An abort may occur before the first FEN. Only trust the actual
    // game-over view in that case, never standalone text on a lobby screen.
    // Prefer the attached result dialog directly. This avoids scanning
    // unrelated windows and ad subtrees while the result is on screen.
    UIView *attached = _resultView;
    NSArray<UIView *> *roots = attached.window ? @[attached] :
        (scene ? scene.windows : (boardWindow ? @[boardWindow] : @[]));
    UIView *button = nil, *native = nil;
    NSString *time = nil;
    for (UIView *root in roots.reverseObjectEnumerator) {
        UIWindow *w = root == attached ? attached.window : (UIWindow *)root;
        if (w.hidden || w.alpha < .05 || (w != _resultView.window && w.windowLevel >= UIWindowLevelAlert)) continue;
        NSString *label = nil;
        UIView *container = nil;
        UIView *candidate = resultButton(root, w, _position.length && (w.isKeyWindow || w == boardWindow), &label, &container);
        if (!candidate) continue;
        if (button) { [self cancel]; return; }
        button = candidate;
        time = label;
        native = container;
    }
    if (!button) {
        [self cancel];
        if (![_handledPosition isEqual:_position]) _handledPosition = nil;
        return;
    }
    UIWindow *window = button.window;
    if (!_cancelButton) {
        if (native ? native == _handledDialog : [_handledPosition isEqual:_position]) return;
        _handledDialog = native;
        _handledPosition = _position;
        _target = button;
        _time = [time copy];
        _due = now + 3;
        _cancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
        _cancelButton.accessibilityIdentifier = @"AutoNewGameCancel";
        _cancelButton.backgroundColor = [UIColor colorWithWhite:.13 alpha:.98];
        _cancelButton.layer.cornerRadius = 13;
        _cancelButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        _cancelButton.titleLabel.adjustsFontSizeToFitWidth = YES;
        [_cancelButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        [_cancelButton addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];
        [window addSubview:_cancelButton];
    }
    if (button != _target || ![_time isEqual:time] || _cancelButton.window != window || now > _due + 1.5) {
        [self cancel];
        return;
    }
    CGFloat width = MIN(310, CGRectGetWidth(window.bounds) - 24);
    _cancelButton.frame = CGRectMake(CGRectGetMidX(window.bounds) - width / 2,
                                     window.safeAreaInsets.top + 6, width, 44);
    if (now < _due) {
        NSString *name = time.length ? [@"New " stringByAppendingString:time] : @"New game";
        NSString *label = [NSString stringWithFormat:@"%@ in %ld s   ·   Cancel", name, (long)ceil(_due - now)];
        [_cancelButton setTitle:label forState:UIControlStateNormal];
        return;
    }
    [self cancel];
    if (!activate(button) && self.notice) self.notice(@"Tap New Game to continue");
}
@end
