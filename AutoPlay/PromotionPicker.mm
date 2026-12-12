#import "PromotionPicker.h"

namespace {
// Read the actual piece whenever the app exposes it, even in a reordered menu.
int pieceIndex(UIView *v) {
    NSString *label = [NSString stringWithFormat:@"%@ %@ %@", v.accessibilityLabel ?: @"",
        v.accessibilityIdentifier ?: @"", [v isKindOfClass:UIButton.class] ? ((UIButton *)v).currentTitle ?: @"" : @""];
    static NSArray *names = @[@[@"queen", @"dame", @"♕", @"♛"], @[@"rook", @"turm", @"♖", @"♜"],
                              @[@"bishop", @"läufer", @"laeufer", @"♗", @"♝"],
                              @[@"knight", @"springer", @"♘", @"♞"]];
    int found = -1;
    for (int i = 0; i < 4; ++i) {
        for (NSString *name in names[i]) {
            if (![label localizedCaseInsensitiveContainsString:name]) continue;
            if (found >= 0 && found != i) return -2;
            found = i;
        }
    }
    return found;
}

bool promotionView(UIView *v) {
    if ([v.accessibilityLabel localizedCaseInsensitiveContainsString:@"promot"] ||
        [v.accessibilityLabel localizedCaseInsensitiveContainsString:@"umwand"]) return true;
    for (; v; v = v.superview)
        if ([NSStringFromClass(v.class) localizedCaseInsensitiveContainsString:@"promot"] ||
            [v.accessibilityIdentifier localizedCaseInsensitiveContainsString:@"promot"]) return true;
    return false;
}

bool enabled(UIView *v) {
    return v.userInteractionEnabled && !(v.accessibilityTraits & UIAccessibilityTraitNotEnabled) &&
           (![v isKindOfClass:UIControl.class] || ((UIControl *)v).enabled);
}

CGPoint center(CGRect rect) { return CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect)); }
}

@implementation CHPromotionPicker {
    __weak UIWindow *_window;
    CGRect _board;
    NSUInteger _index;
    NSHashTable<UIView *> *_existing;
}

- (instancetype)initWithWindow:(UIWindow *)window boardFrame:(CGRect)frame piece:(unichar)piece {
    if ((self = [super init])) {
        _window = window;
        _board = frame;
        _index = [@"qrbn" rangeOfString:[NSString stringWithCharacters:&piece length:1]].location;
        if (_index == NSNotFound) return nil;
        _existing = [NSHashTable weakObjectsHashTable];
        [self scan:YES];
    }
    return self;
}

// Chess.com's compact picker is a square centered on the board, with four
// separate cells. Its screen order stays Q/R/B/N when playing Black.
- (UIView *)gridChoice:(UIView *)panel {
    UIView *cells[4] = {};
    int known[4] = {-1, -1, -1, -1};
    int labeled = 0;
    CGFloat size = CGRectGetWidth(panel.bounds);
    for (UIView *v in panel.subviews) {
        if (v.hidden || v.alpha < .05) continue;
        CGRect r = v.frame;
        if (r.size.width < size * .20 || r.size.width > size * .54 ||
            r.size.height < size * .20 || r.size.height > size * .54) continue;
        CGPoint p = center(r);
        CGFloat x = (p.x - CGRectGetMinX(panel.bounds)) / size;
        CGFloat y = (p.y - CGRectGetMinY(panel.bounds)) / CGRectGetHeight(panel.bounds);
        if (fabs(fabs(x - .5) - .25) > .09 || fabs(fabs(y - .5) - .25) > .09) return nil;
        int i = (x > .5) + 2 * (y > .5);
        if (cells[i]) return nil;
        if (![v isKindOfClass:UIControl.class] && ![v isKindOfClass:UIImageView.class] &&
            !(v.accessibilityTraits & UIAccessibilityTraitButton) && !promotionView(panel)) return nil;
        if ([v isKindOfClass:UIButton.class] && ((UIButton *)v).currentTitle.length && pieceIndex(v) < 0)
            return nil;
        CGPoint point = [panel convertPoint:p toView:_window];
        UIView *hit = [_window hitTest:point withEvent:nil];
        if (!hit || ![hit isDescendantOfView:panel]) return nil;
        if (![hit isDescendantOfView:v] && (hit != panel || ![v isKindOfClass:UIImageView.class])) return nil;
        if (hit != panel && !enabled(v)) return nil;
        cells[i] = v;
        known[i] = pieceIndex(v);
        if (known[i] == -2) return nil;
        if (known[i] >= 0) ++labeled;
    }
    UIView *choice = nil;
    for (int i = 0; i < 4; ++i) {
        if (!cells[i]) return nil;
        if (!labeled || known[i] != int(_index)) continue;
        if (choice) return nil;
        choice = cells[i];
    }
    return labeled ? choice : cells[_index];
}

- (UIView *)scan:(BOOL)before {
    if (!_window) return nil;
    NSMutableArray *stack = [NSMutableArray arrayWithObject:_window];
    UIView *choice = nil;
    int visited = 0;
    while (stack.count) {
        if (++visited > 1800) return nil;
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if (v.hidden || v.alpha < .05 || !v.userInteractionEnabled) continue;
        [stack addObjectsFromArray:v.subviews];
        if (before) { [_existing addObject:v]; continue; }
        UIView *candidate = nil;
        if (v.subviews.count >= 4 && ![_existing containsObject:v]) {
            CGRect r = [v convertRect:v.bounds toView:_window];
            CGFloat side = CGRectGetWidth(_board);
            if (r.size.width >= side * .24 && r.size.width <= side * .40 &&
                fabs(r.size.width - r.size.height) < side * .025 &&
                fabs(center(r).x - center(_board).x) < side * .04 &&
                fabs(center(r).y - center(_board).y) < side * .04)
                candidate = [self gridChoice:v];
        }
        if ([v isKindOfClass:UIControl.class] && enabled(v) && !CGRectIsEmpty(v.bounds) &&
            pieceIndex(v) == int(_index) && promotionView(v)) {
            CGPoint p = [v convertPoint:center(v.bounds) toView:_window];
            if ([[_window hitTest:p withEvent:nil] isDescendantOfView:v]) candidate = v;
        }
        if (candidate && choice && choice != candidate) return nil;
        if (candidate) choice = candidate;
    }
    return choice;
}

- (UIView *)choice { return [self scan:NO]; }
@end
