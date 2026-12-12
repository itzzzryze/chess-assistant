#include <initializer_list>
#import "NewGameQueue.h"

namespace {
NSString *compact(NSString *text) {
    if (!text.length || text.length > 80) return nil;
    return [[text.lowercaseString componentsSeparatedByCharactersInSet:
             NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}

NSString *timeControl(NSString *text) {
    if (![text hasPrefix:@"ne"] || text.length > 32) return nil;
    static NSRegularExpression *pattern = [NSRegularExpression regularExpressionWithPattern:
        @"^(?:neue(?:partie|s(?:spiel)?)?|new(?:game)?)([0-9]{1,3}(?:[+|][0-9]{1,3}|min(?:uten|utes)?\\.?|m))$"
        options:0 error:nil];
    NSTextCheckingResult *match = [pattern firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    return match ? [text substringWithRange:[match rangeAtIndex:1]] : nil;
}

UIView *buttonFor(UIView *view) {
    for (UIView *v = view; v; v = v.superview) {
        if ([v isKindOfClass:UIControl.class]) return v;
        if (v.isAccessibilityElement && (v.accessibilityTraits & UIAccessibilityTraitButton)) return v;
    }
    return nil;
}

BOOL actionable(UIView *button, UIWindow *window) {
    if (!button || button.window != window || !button.userInteractionEnabled ||
        (button.accessibilityTraits & UIAccessibilityTraitNotEnabled)) return NO;
    if ([button isKindOfClass:UIControl.class] && !((UIControl *)button).enabled) return NO;
    CGPoint p = [button convertPoint:CGPointMake(CGRectGetMidX(button.bounds), CGRectGetMidY(button.bounds))
                             toView:window];
    return [[window hitTest:p withEvent:nil] isDescendantOfView:button];
}

// Look for the result dialog's pair of actions and an independent result
// heading or review label above it. Neither screen coordinates nor the time
// control are hard-coded. Never choose between competing New Game buttons.
UIView *resultButton(UIWindow *window, NSString **time) {
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:window];
    UIView *found = nil;
    NSString *control = nil;
    NSMutableArray<NSValue *> *rematches = [NSMutableArray array];
    CGFloat headingY = CGFLOAT_MAX;
    int visited = 0;
    while (stack.count) {
        if (++visited > 1800) return nil;
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if (v.hidden || v.alpha < .05) continue;
        [stack addObjectsFromArray:v.subviews];
        NSString *label = nil;
        if ([v isKindOfClass:UILabel.class]) label = ((UILabel *)v).text;
        else if ([v isKindOfClass:UIButton.class]) label = ((UIButton *)v).currentTitle;
        else if (!v.isAccessibilityElement ||
                 !(v.accessibilityTraits & (UIAccessibilityTraitButton | UIAccessibilityTraitStaticText))) continue;
        NSString *text = compact(label.length ? label : v.accessibilityLabel);
        if (!text.length) continue;
        BOOL rematch = [text isEqual:@"revanche"] || [text isEqual:@"rematch"];
        BOOL heading = [text isEqual:@"partie-analyse"] || [text isEqual:@"partieanalyse"] ||
            [text isEqual:@"gamereview"] || [text isEqual:@"weißgewinnt"] || [text isEqual:@"weissgewinnt"] ||
            [text isEqual:@"schwarzgewinnt"] || [text isEqual:@"remis"] || [text isEqual:@"whitewins"] ||
            [text isEqual:@"blackwins"] || [text isEqual:@"draw"] || [text isEqual:@"drawngame"];
        NSString *value = timeControl(text);
        if (!value && !heading && !rematch) continue;
        CGRect rect = [v convertRect:v.bounds toView:window];
        if (CGRectIsEmpty(rect) || !CGRectIntersectsRect(window.bounds, rect)) continue;
        if (heading) headingY = MIN(headingY, CGRectGetMidY(rect));
        if (rematch) [rematches addObject:[NSValue valueWithCGRect:rect]];
        if (value) {
            UIView *candidate = buttonFor(v);
            if (!candidate) continue;
            if (found && (found != candidate || ![control isEqual:value])) return nil;
            found = candidate;
            control = value;
        }
    }
    if (!actionable(found, window)) return nil;
    CGRect rect = [found convertRect:found.bounds toView:window];
    if (headingY >= CGRectGetMinY(rect)) return nil;
    for (NSValue *item in rematches) {
        CGRect other = item.CGRectValue;
        if (CGRectGetMaxX(other) <= CGRectGetMinX(rect) + 2 &&
            fabs(CGRectGetMidY(other) - CGRectGetMidY(rect)) < CGRectGetHeight(rect) * .6) {
            *time = control;
            return found;
        }
    }
    return nil;
}

void activate(UIView *button) {
    if ([button isKindOfClass:UIControl.class]) {
        UIControl *control = (UIControl *)button;
        for (UIControlEvents event : {UIControlEventTouchUpInside, UIControlEventPrimaryActionTriggered}) {
            if (control.allControlEvents & event) {
                [control sendActionsForControlEvents:event];
                return;
            }
        }
    }
    [button accessibilityActivate];
}
} // namespace

@implementation CHNewGameQueue {
    __weak UIWindow *_window;
    __weak UIView *_target;
    NSString *_position, *_handledPosition, *_time;
    UIButton *_cancelButton;
    NSTimeInterval _due;
}

- (void)observePosition:(NSString *)fen inWindow:(UIWindow *)window {
    if (!window || !fen.length) return;
    if (_window != window || ![_position isEqual:fen]) {
        [self cancel];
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
    UIWindow *window = _window;
    if (!enabled || !window.isKeyWindow || window.hidden ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        [self cancel];
        return;
    }
    if (!_cancelButton && [_handledPosition isEqual:_position]) return;
    NSString *time = nil;
    UIView *button = resultButton(window, &time);
    if (!button) {
        [self cancel];
        if (![_handledPosition isEqual:_position]) _handledPosition = nil;
        return;
    }
    if (!_cancelButton) {
        BOOL handled = _handledPosition != nil;
        _handledPosition = _position;
        if (handled) return;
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
    if (button != _target || ![_time isEqual:time] || _cancelButton.window != window ||
        now > _due + 1.5) {
        [self cancel];
        return;
    }
    CGFloat width = MIN(310, CGRectGetWidth(window.bounds) - 24);
    _cancelButton.frame = CGRectMake(CGRectGetMidX(window.bounds) - width / 2,
                                     window.safeAreaInsets.top + 6, width, 44);
    if (now < _due) {
        NSString *title = [NSString stringWithFormat:@"New %@ in %ld s   ·   Cancel", time, (long)ceil(_due - now)];
        [_cancelButton setTitle:title forState:UIControlStateNormal];
        return;
    }
    // Consume this result before dispatch, even if the app immediately
    // rebuilds the dialog or delivers another position synchronously.
    [self cancel];
    activate(button);
}
@end
