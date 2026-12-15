#import "Launcher.h"
#import "CapturePrivacy.h"

@implementation CHLauncherWindow {
    CGPoint _start, _previous;
    BOOL _dragging;
    CFTimeInterval _holdBegan;
    UILabel *_ready;
}

- (BOOL)canBecomeKeyWindow { return NO; }

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIButton *button = _button;
    if (!button || button.window != self || button.hidden || !button.userInteractionEnabled) return nil;
    return [button pointInside:[button convertPoint:point fromView:self] withEvent:event] ? button : nil;
}

- (void)installButton:(UIButton *)button {
    _button = button;
    [CHOverlayContent(self.rootViewController.view, CHOverlaySlot::Launcher) addSubview:button];
    [button addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]];
    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc]
        initWithTarget:self action:@selector(press:)];
    press.minimumPressDuration = .45;
    [button addGestureRecognizer:press];
}

// A passive caption in the launcher's window. It never receives touches
// or changes the host board's layout, even when dragged over a square.
- (void)showPremove:(NSString *)text opacity:(CGFloat)opacity {
    if (!text.length) { _ready.hidden = YES; return; }
    if (!_ready) {
        _ready = [UILabel new];
        _ready.textAlignment = NSTextAlignmentCenter;
        _ready.font = [UIFont boldSystemFontOfSize:11];
        _ready.textColor = [UIColor colorWithRed:.72 green:.95 blue:.52 alpha:1];
        _ready.backgroundColor = [UIColor colorWithWhite:.10 alpha:.95];
        _ready.layer.cornerRadius = 6;
        _ready.clipsToBounds = YES;
        _ready.userInteractionEnabled = NO;
        [_button.superview addSubview:_ready];
    }
    _ready.alpha = opacity;
    _ready.hidden = NO;
    _ready.text = [@"↳ " stringByAppendingString:text];
    [self positionCaption];
}

- (void)positionCaption {
    if (!_ready || _ready.hidden) return;
    CGRect b = _button.frame;
    UIView *container = _button.superview;
    CGRect limits = UIEdgeInsetsInsetRect(container.bounds, container.safeAreaInsets);
    CGFloat width = MAX(b.size.width, ceil(_ready.intrinsicContentSize.width) + 10);
    CGFloat x = MAX(CGRectGetMinX(limits), MIN(CGRectGetMidX(b) - width / 2, CGRectGetMaxX(limits) - width));
    CGFloat y = CGRectGetMaxY(b) + 2;
    if (y + 18 > CGRectGetMaxY(limits)) y = CGRectGetMinY(b) - 20;
    _ready.frame = CGRectMake(x, y, width, 18);
}

- (void)moveButtonBy:(CGPoint)delta {
    UIView *container = _button.superview;
    CGRect limits = UIEdgeInsetsInsetRect(container.bounds, container.safeAreaInsets);
    CGRect f = _button.frame;
    f.origin.x = MAX(CGRectGetMinX(limits), MIN(f.origin.x + delta.x, CGRectGetMaxX(limits) - f.size.width));
    f.origin.y = MAX(CGRectGetMinY(limits), MIN(f.origin.y + delta.y, CGRectGetMaxY(limits) - f.size.height));
    _button.frame = f;
    [self positionCaption];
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
        _holdBegan = CACurrentMediaTime();
    } else if (press.state == UIGestureRecognizerStateChanged || press.state == UIGestureRecognizerStateEnded) {
        if (hypot(point.x - _start.x, point.y - _start.y) >= 8) _dragging = YES;
        if (_dragging) {
            [self moveButtonBy:CGPointMake(point.x - _previous.x, point.y - _previous.y)];
            _previous = point;
        } else if (press.state == UIGestureRecognizerStateEnded) {
            // The launcher remains reachable even if the secure menu renders blank.
            if (_recoverPrivacy && CACurrentMediaTime() - _holdBegan >= 2.5 && _recoverPrivacy()) return;
            if (_onHold) _onHold();
        }
    }
}
@end
