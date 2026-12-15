#import "Launcher.h"

@implementation CHLauncherWindow {
    CGPoint _start, _previous;
    BOOL _dragging;
}

- (BOOL)canBecomeKeyWindow { return NO; }

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIButton *button = _button;
    if (!button || button.window != self || button.hidden || !button.userInteractionEnabled) return nil;
    return [button pointInside:[button convertPoint:point fromView:self] withEvent:event] ? button : nil;
}

- (void)installButton:(UIButton *)button {
    _button = button;
    [self.rootViewController.view addSubview:button];
    [button addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]];
    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc]
        initWithTarget:self action:@selector(press:)];
    press.minimumPressDuration = .45;
    [button addGestureRecognizer:press];
}

- (void)moveButtonBy:(CGPoint)delta {
    UIView *container = _button.superview;
    CGRect limits = UIEdgeInsetsInsetRect(container.bounds, container.safeAreaInsets);
    CGRect f = _button.frame;
    f.origin.x = MAX(CGRectGetMinX(limits), MIN(f.origin.x + delta.x, CGRectGetMaxX(limits) - f.size.width));
    f.origin.y = MAX(CGRectGetMinY(limits), MIN(f.origin.y + delta.y, CGRectGetMaxY(limits) - f.size.height));
    _button.frame = f;
}

- (void)pan:(UIPanGestureRecognizer *)pan {
    [self moveButtonBy:[pan translationInView:self]];
    [pan setTranslation:CGPointZero inView:self];
}

// A slow drag can outlast the long-press threshold before the pan starts.
// In that case keep moving the button and never issue the pause command.
- (void)press:(UILongPressGestureRecognizer *)press {
    CGPoint point = [press locationInView:self];
    if (press.state == UIGestureRecognizerStateBegan) {
        _start = _previous = point;
        _dragging = NO;
    } else if (press.state == UIGestureRecognizerStateChanged || press.state == UIGestureRecognizerStateEnded) {
        if (hypot(point.x - _start.x, point.y - _start.y) >= 8) _dragging = YES;
        if (_dragging) {
            [self moveButtonBy:CGPointMake(point.x - _previous.x, point.y - _previous.y)];
            _previous = point;
        } else if (press.state == UIGestureRecognizerStateEnded && _onHold) {
            _onHold();
        }
    }
}
@end
