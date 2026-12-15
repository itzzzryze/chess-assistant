#import "CapturePrivacy.h"

// UITextField's secure rendering is supported for passwords. Extending it to
// other views is experimental. Never move a host view or its backing layer.
@interface CHPrivacyField : UITextField
@end
@implementation CHPrivacyField
- (BOOL)canBecomeFirstResponder { return NO; }
- (CGRect)textRectForBounds:(CGRect)bounds { return bounds; }
- (CGRect)editingRectForBounds:(CGRect)bounds { return bounds; }
@end

@interface CHOverlaySurface : UIView
@property(nonatomic) CHOverlaySlot slot;
@property(nonatomic, readonly) UIView *content;
@property(nonatomic, readonly) BOOL unavailable;
- (void)applyPrivacy;
@end

static BOOL requested;
static NSHashTable<CHOverlaySurface *> *surfaces;

void CHSetCapturePrivacy(BOOL enabled) {
    if (enabled == requested) return;
    requested = enabled;
    // Finish any ongoing ImGui/Metal draw before changing view ancestry.
    dispatch_async(dispatch_get_main_queue(), ^{
        for (CHOverlaySurface *surface in surfaces.allObjects) [surface applyPrivacy];
    });
}

BOOL CHCaptureUnavailable(void) {
    for (CHOverlaySurface *surface in surfaces)
        if (surface.window && surface.unavailable) return YES;
    return NO;
}

@implementation CHOverlaySurface {
    CHPrivacyField *_field;
    __weak UIView *_canvas;
    BOOL _installing;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.opaque = NO;
        self.backgroundColor = UIColor.clearColor;
        _content = [[UIView alloc] initWithFrame:self.bounds];
        _content.opaque = NO;
        _content.backgroundColor = UIColor.clearColor;
        _content.autoresizingMask = self.autoresizingMask;
        [self addSubview:_content];
        if (!surfaces) surfaces = [NSHashTable weakObjectsHashTable];
        [surfaces addObject:self];
    }
    return self;
}

// Empty space passes through to the board. The field must never intercept
// touches intended for the menu or the countdown's Cancel button.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden || !self.userInteractionEnabled || self.alpha <= .01 ||
        ![self pointInside:point withEvent:event]) return nil;
    UIView *hit = [_content hitTest:[_content convertPoint:point fromView:self] withEvent:event];
    return hit == _content ? nil : hit;
}

- (void)restoreContent {
    if (_content.superview != self) [self addSubview:_content];
    _content.frame = self.bounds;
    [_field removeFromSuperview];
    _field = nil;
    _canvas = nil;
}

- (void)applyPrivacy {
    if (!requested) {
        _unavailable = NO;
        [self restoreContent];
        return;
    }
    if (_field || CGRectIsEmpty(self.bounds)) return;
    _installing = YES;
    _field = [[CHPrivacyField alloc] initWithFrame:self.bounds];
    _field.autoresizingMask = self.autoresizingMask;
    _field.opaque = NO;
    _field.backgroundColor = UIColor.clearColor;
    _field.borderStyle = UITextBorderStyleNone;
    _field.isAccessibilityElement = NO;
    _field.secureTextEntry = YES;
    [self insertSubview:_field belowSubview:_content];
    [_field setNeedsLayout];
    [_field layoutIfNeeded];
    for (UIView *child in _field.subviews) {
        // Do not guess by subview index if UIKit changes its implementation.
        NSString *name = NSStringFromClass(child.class);
        if (![name hasSuffix:@"CanvasView"] || ![name containsString:@"Text"] ||
            child.hidden || child.alpha <= .01 || CGRectIsEmpty(child.bounds)) continue;
        _canvas = child;
        break;
    }
    _installing = NO;
    _unavailable = !_canvas;
    if (!_canvas) { [self restoreContent]; return; }
    for (UIGestureRecognizer *gesture in _field.gestureRecognizers) gesture.enabled = NO;
    // A one-line field may lay out a narrow text area. Allow the full
    // overlay to draw, retaining the field's own full-size boundary.
    _canvas.clipsToBounds = NO;
    _canvas.userInteractionEnabled = YES;
    [_canvas addSubview:_content];
    _content.frame = [self convertRect:self.bounds toView:_canvas];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (_installing) return;
    if (requested && !_field && !_unavailable) [self applyPrivacy];
    if (_field && (!_canvas || _canvas.superview != _field || _content.superview != _canvas ||
                   _canvas.hidden || _canvas.alpha <= .01)) {
        _unavailable = YES;
        [self restoreContent];
    }
    if (_canvas) _content.frame = [self convertRect:self.bounds toView:_canvas];
}
@end

UIView *CHOverlayContent(UIView *parent, CHOverlaySlot slot, UIView *above) {
    if (!parent) return nil;
    for (UIView *view in parent.subviews) {
        if (![view isKindOfClass:CHOverlaySurface.class]) continue;
        CHOverlaySurface *candidate = (CHOverlaySurface *)view;
        if (candidate.slot == slot) return candidate.content;
    }
    CHOverlaySurface *surface = [[CHOverlaySurface alloc] initWithFrame:parent.bounds];
    surface.slot = slot;
    if (slot == CHOverlaySlot::Board) surface.layer.zPosition = 9999;
    if (above && above.superview == parent) [parent insertSubview:surface aboveSubview:above];
    else [parent addSubview:surface];
    if (requested) [surface applyPrivacy];
    return surface.content;
}

// The score strip can migrate between clipping ancestors. The banner is
// transient. Neither should leave an empty full-screen field in the host.
void CHRemoveSingleOverlay(UIView *view) {
    UIView *ancestor = view.superview;
    while (ancestor && ![ancestor isKindOfClass:CHOverlaySurface.class]) ancestor = ancestor.superview;
    [view removeFromSuperview];
    CHOverlaySurface *surface = (CHOverlaySurface *)ancestor;
    if (surface && (surface.slot == CHOverlaySlot::Score || surface.slot == CHOverlaySlot::Banner)
        && !surface.content.subviews.count) [surface removeFromSuperview];
}
