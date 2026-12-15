#import "NewGameQueue.h"
#import "../Menu/CapturePrivacy.h"
#import "BoardInput.h"
#import "ResultReader.h"
#include <initializer_list>

// The standard sheet and the live sheet with an ad have distinct outlets.
@protocol CHResultActions
- (UIControl *)createNewGameButton;
- (UIControl *)startNewGameButton;
- (void)newGameTapped;
- (void)newGame:(UIControl *)sender;
@end

BOOL CHIsGameResultHost(UIView *view) {
    static Class standard = NSClassFromString(@"CHStandardGameOverView");
    static Class live = NSClassFromString(@"CHLiveGameOverView");
    return (standard && [view isKindOfClass:standard]) || (live && [view isKindOfClass:live]) ||
           ([view respondsToSelector:@selector(createNewGameButton)] &&
            [view respondsToSelector:@selector(newGame:)]) ||
           ([view respondsToSelector:@selector(startNewGameButton)] &&
            [view respondsToSelector:@selector(newGameTapped)]);
}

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
    if ([dialog respondsToSelector:@selector(startNewGameButton)]) {
        UIControl *button = [(id<CHResultActions>)dialog startNewGameButton];
        if ([button isKindOfClass:UIControl.class] && [button isDescendantOfView:dialog]) return button;
    }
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
        for (UIControlEvents event : {UIControlEventTouchUpInside, UIControlEventPrimaryActionTriggered}) {
            NSArray *actions = [button actionsForTarget:dialog forControlEvent:event];
            if ([actions containsObject:@"newGame:"] || [actions containsObject:@"newGameTapped"]) return button;
        }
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
    int visited = 0;
    while (stack.count) {
        if (++visited > 6000) return nil;
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if (v.hidden || v.alpha < .05) continue;
        if ([v.accessibilityIdentifier isEqual:@"AutoNewGameCancel"] ||
            [NSStringFromClass(v.class) containsString:@"WebView"]) continue;
        if (CHIsGameResultHost(v)) {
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

BOOL activate(UIView *button, UIView *dialog) {
    if ([button isKindOfClass:UIControl.class]) {
        UIControl *control = (UIControl *)button;
        // A live button can have a separate animation target on touch-up.
        // Deliver the host's New Game action once, with its own sender.
        if (dialog && nativeButton(dialog) == control) {
            for (SEL action : {@selector(newGameTapped), @selector(newGame:)}) {
                if (![dialog respondsToSelector:action]) continue;
                BOOL wired = NO;
                for (UIControlEvents event : {UIControlEventTouchUpInside, UIControlEventPrimaryActionTriggered})
                    wired |= [[control actionsForTarget:dialog forControlEvent:event] containsObject:NSStringFromSelector(action)];
                if (wired || !control.allControlEvents)
                    return [UIApplication.sharedApplication sendAction:action to:dialog from:control forEvent:nil];
            }
        }
        // The paired live-game button may be wired to a controller, not
        // the dialog. Prefer the actual selector over visual feedback.
        for (UIControlEvents event : {UIControlEventPrimaryActionTriggered, UIControlEventTouchUpInside}) {
            for (id target in control.allTargets) {
                if (target==NSNull.null) continue;
                for (NSString *name in [control actionsForTarget:target forControlEvent:event]) {
                    if (![@[@"newGameTapped", @"newGame:", @"newGameButtonPressed:"] containsObject:name]) continue;
                    SEL action=NSSelectorFromString(name);
                    if ([target respondsToSelector:action])
                        return [UIApplication.sharedApplication sendAction:action to:target from:control forEvent:nil];
                }
            }
        }
        for (UIControlEvents event : {UIControlEventPrimaryActionTriggered, UIControlEventTouchUpInside}) {
            if (control.allControlEvents & event) {
                [control sendActionsForControlEvents:event];
                return YES;
            }
        }
    }
    return [button accessibilityActivate];
}

BOOL activateScreen(CHScreenResult *screen) {
    if (!screen.stillVisible) return NO;
    UIView *button=screen.button;
    UIWindow *window=button.window;
    if ([button isKindOfClass:UIControl.class]) {
        if (!actionable(button,window)) return NO;
        if (activate(button,nil)) return YES;
    }
    // A rendered label may have an activation handler without the Button
    // trait. It can also be the child of a separate accessible button.
    NSObject *element=screen.element;
    for (int i=0; element && i<6; ++i) {
        if (element!=button && [CHNewGameTime(element.accessibilityLabel) isEqual:screen.time] &&
            !(element.accessibilityTraits & UIAccessibilityTraitNotEnabled) &&
            [element accessibilityActivate]) return YES;
        if (![element isKindOfClass:UIAccessibilityElement.class]) break;
        element=((UIAccessibilityElement *)element).accessibilityContainer;
    }
    if ([button isKindOfClass:UIControl.class] || !screen.stillVisible) return NO;
    if ([CHNewGameTime(button.accessibilityLabel) isEqual:screen.time] && [button accessibilityActivate]) return YES;
    // OCR-only sheets can draw both choices inside one view. Use the
    // verified right-hand label center, never the center of the whole sheet.
    return screen.stillVisible && CHTapResultView(button,screen.center);
}
} // namespace

NSString *CHNewGameTime(NSString *title) { return timeControl(compact(title)); }

@implementation CHNewGameQueue {
    __weak UIWindow *_window;
    __weak UIView *_target, *_pendingDialog, *_handledDialog;
    NSString *_position, *_handledPosition, *_time, *_lastStatus;
    UIButton *_cancelButton;
    NSTimeInterval _due;
    NSString *_outcome;
    CGPoint _center;
    int _attempts;
}
@synthesize resultView = _resultView;

- (instancetype)init {
    if ((self = [super init])) _bannerOpacity = 1;
    return self;
}

- (void)setBannerOpacity:(CGFloat)value {
    _bannerOpacity = MIN(1, MAX(0, value));
    _cancelButton.alpha = _bannerOpacity;
}

- (void)status:(NSString *)message {
    if ([_lastStatus isEqual:message]) return;
    _lastStatus = message;
    if (_trace) _trace(message);
}

- (void)setResultView:(UIView *)view {
    if (_resultView == view) return;
    [self pause];
    _resultView = view;
    _screenResult = nil;
    _handledDialog = nil;
    _handledPosition = nil;
    [self status:view ? [@"Result view " stringByAppendingString:NSStringFromClass(view.class)] : @"Result dismissed"];
}

- (void)observePosition:(NSString *)fen inWindow:(UIWindow *)window {
    if (!window || !fen.length) return;
    if (_window != window || ![_position isEqual:fen]) {
        if (!_pendingDialog) [self pause];
        _window = window;
        _position = [fen copy];
    }
}

- (void)cancel {
    if (_cancelButton) {
        _handledDialog = _pendingDialog;
        _handledPosition = _position;
        [self status:@"Canceled by user"];
    }
    [self pause];
}

- (void)pause {
    CHRemoveSingleOverlay(_cancelButton);
    _cancelButton = nil;
    _pendingDialog = nil;
    _target = nil;
    _time = _outcome = nil;
    _attempts = 0;
}

- (void)pollAt:(NSTimeInterval)now enabled:(BOOL)enabled {
    if (!enabled || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        [self pause];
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
    CHScreenResult *screen = _screenResult;
    if (screen) {
        // A rendered sheet must still match at the time of activation.
        if (screen.host != attached || !screen.stillVisible ||
            NSProcessInfo.processInfo.systemUptime - screen.readAt > 1.8) {
            [self pause];
            return;
        }
        button = screen.button;
        time = screen.time;
        native = attached;
        roots = @[];
    }
    for (UIView *root in roots.reverseObjectEnumerator) {
        UIWindow *w = root == attached ? attached.window : (UIWindow *)root;
        if (w.hidden || w.alpha < .05 || (w != _resultView.window && w.windowLevel >= UIWindowLevelAlert)) continue;
        NSString *label = nil;
        UIView *container = nil;
        BOOL trustedSheet = root == attached;
        UIView *candidate = resultButton(root, w, trustedSheet || (_position.length && (w.isKeyWindow || w == boardWindow)), &label, &container);
        if (!candidate) continue;
        if (button) { [self pause]; return; }
        button = candidate;
        time = label;
        native = container ?: (trustedSheet ? attached : nil);
    }
    if (!button) {
        [self pause];
        if (attached.window && _handledDialog != attached) [self status:@"Waiting for a visible, enabled New Game button"];
        if (![_handledPosition isEqual:_position]) _handledPosition = nil;
        return;
    }
    UIWindow *window = button.window;
    if (!_cancelButton) {
        if (native ? native == _handledDialog : [_handledPosition isEqual:_position]) return;
        _pendingDialog = native;
        _target = button;
        _time = [time copy];
        _outcome = screen.outcome;
        _center = screen.center;
        _due = now + 3;
        [self status:@"New Game countdown started"];
        _cancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
        _cancelButton.accessibilityIdentifier = @"AutoNewGameCancel";
        _cancelButton.backgroundColor = [UIColor colorWithWhite:.13 alpha:.98];
        _cancelButton.layer.cornerRadius = 13;
        _cancelButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        _cancelButton.titleLabel.adjustsFontSizeToFitWidth = YES;
        [_cancelButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        [_cancelButton addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];
        _cancelButton.alpha = _bannerOpacity;
        [CHOverlayContent(window, CHOverlaySlot::Banner) addSubview:_cancelButton];
    }
    // Animating sheets may recreate the hit view between OCR samples.
    // Only keep the countdown for the same host, outcome and label position.
    BOOL stable = screen ? ([_outcome isEqual:screen.outcome] &&
        hypot(_center.x-screen.center.x,_center.y-screen.center.y)<9) : (!_outcome && button==_target);
    if (!stable || ![_time isEqual:time] || _cancelButton.window != window ||
        _pendingDialog != native || now > _due + 1.5) {
        [self pause];
        [self status:@"Result layout changed, waiting for a stable button"];
        return;
    }
    CGFloat width = MIN(310, CGRectGetWidth(window.bounds) - 24);
    // Keep the result heading unobscured while Vision rechecks a sheet.
    CGFloat y = screen ? CGRectGetMaxY(window.bounds) - window.safeAreaInsets.bottom - 50 :
                         window.safeAreaInsets.top + 6;
    _cancelButton.frame = CGRectMake(CGRectGetMidX(window.bounds) - width / 2, y, width, 44);
    if (now < _due) {
        NSString *name = time.length ? [@"New " stringByAppendingString:time] : @"New game";
        NSString *label = [NSString stringWithFormat:@"%@ in %ld s   ·   Cancel", name, (long)ceil(_due - now)];
        [_cancelButton setTitle:label forState:UIControlStateNormal];
        return;
    }
    BOOL sent = screen ? activateScreen(screen) : activate(button,native);
    if (!sent && _cancelButton && _attempts++<2) {
        [self status:@"Waiting for New Game action to become available"];
        [_cancelButton setTitle:@"Checking New Game   ·   Cancel" forState:UIControlStateNormal];
        return;
    }
    if (_cancelButton) {
        _handledDialog = native;
        _handledPosition = _position;
        [self pause];
    }
    [self status:sent ? @"New Game action sent" : @"New Game action unavailable"];
    if (!sent && self.notice) self.notice(@"Tap New Game to continue");
}
@end
