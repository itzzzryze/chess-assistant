#import "PlayerClock.h"
#import <QuartzCore/QuartzCore.h>

using namespace autoplay;

namespace {
bool visible(UIView *view) {
    for (UIView *v = view; v; v = v.superview)
        if (v.hidden || v.alpha < 0.05) return false;
    return view.window && !CGRectIsEmpty(view.bounds);
}

bool clockHint(NSString *name) {
    if (!name.length) return false;
    for (NSString *key in @[@"clock", @"timer", @"timeleft", @"time_left", @"remainingtime", @"timelabel"])
        if ([name localizedCaseInsensitiveContainsString:key]) return true;
    return false;
}

bool clockRole(UIView *view) {
    UIView *v = view;
    for (int i = 0; v && i < 3; ++i, v = v.superview)
        if (clockHint(NSStringFromClass(v.class)) || clockHint(v.accessibilityIdentifier)) return true;
    return false;
}

double timeValue(NSString *text, bool role) {
    if (![text isKindOfClass:NSString.class] || !text.length || text.length > 40) return NoClock;
    // Arabic-Indic digits, bidi marks and spaced colons occur in localized clocks.
    char buf[40];
    size_t n = 0;
    for (NSUInteger i = 0; i < text.length; ++i) {
        unichar c = [text characterAtIndex:i];
        if (c == 0x200e || c == 0x200f || c == 0x061c) continue;
        if (c == ' ' || c == 0xa0 || c == 0x2009 || c == 0x202f) {
            if (n && buf[n - 1] != ':' && i + 1 < text.length && [text characterAtIndex:i + 1] != ':')
                return NoClock;
            continue;
        }
        if (c >= 0x0660 && c <= 0x0669) c = '0' + c - 0x0660;
        if (c >= 0x06f0 && c <= 0x06f9) c = '0' + c - 0x06f0;
        if (c == 0x2236 || c == 0xff1a) c = ':';
        if (c == 0x066b) c = '.';
        if (c > 127) return NoClock;
        buf[n++] = char(c);
    }
    return parseClock({buf, n}, role);
}

double readValue(UIView *view, bool role) {
    if ([view isKindOfClass:UILabel.class]) {
        double seconds = timeValue(((UILabel *)view).text, role);
        if (seconds >= 0) return seconds;
    }
    if (!role) return NoClock;
    double seconds = timeValue(view.accessibilityValue, true);
    if (seconds >= 0) return seconds;
    seconds = timeValue(view.accessibilityLabel, true);
    if (seconds >= 0) return seconds;
    for (CALayer *layer in view.layer.sublayers) {
        if (![layer isKindOfClass:CATextLayer.class] || layer.hidden || layer.opacity < .05) continue;
        id value = ((CATextLayer *)layer).string;
        if ([value isKindOfClass:NSAttributedString.class]) value = [value string];
        seconds = timeValue(value, true);
        if (seconds >= 0) return seconds;
    }
    return NoClock;
}

bool geometry(UIView *view, CGRect board, ClockCandidate& candidate) {
    if (CGRectIsEmpty(view.bounds)) return false;
    CGRect rect = [view convertRect:view.bounds toView:view.window];
    if (!CGRectIntersectsRect(rect, view.window.bounds)) return false;
    const CGFloat unit = CGRectGetWidth(board) / 8;
    if (unit <= 1 || CGRectGetHeight(rect) > 2.2 * unit || CGRectGetWidth(rect) < 8) return false;
    const CGFloat mid = CGRectGetMidY(rect);
    candidate.below = mid >= CGRectGetMidY(board);
    candidate.distance = (candidate.below ? mid - CGRectGetMaxY(board) : CGRectGetMinY(board) - mid) / unit;
    candidate.x = (CGRectGetMidX(rect) - CGRectGetMinX(board)) / CGRectGetWidth(board);
    return candidate.distance >= -0.12 && candidate.distance <= 3.2 && candidate.x >= -.4 && candidate.x <= 1.4;
}

} // namespace

@implementation CHPlayerClock {
    __weak UIView *_board;
    __weak UIView *_label;
    BOOL _role;
    double _scanAt;
    ClockSide _source;
}
- (void)reset {
    _label = nil;
    _board = nil;
    _scanAt = 0;
}

- (double)readBoard:(UIView *)board player:(NSInteger)player flipped:(BOOL)flipped side:(ClockSide)side {
    if (!board.window || player < 0 || side == ClockSide::Off || !visible(board)) {
        [self reset];
        return NoClock;
    }
    const BOOL below = useLowerClock(side, int(player), flipped);
    if (_board != board || _source != side || _below != below) [self reset];
    _board = board;
    _source = side;
    _below = below;

    const double now = NSProcessInfo.processInfo.systemUptime;
    const CGRect bounds = [board convertRect:board.bounds toView:board.window];
    UIView *known = _label;
    // Re-read text on every tick, but only walk the hierarchy on a cache miss
    // or to periodically check for replacement/ambiguous labels.
    if (now < _scanAt) {
        if (!known) return NoClock;
        ClockCandidate c{};
        if (known.window == board.window && visible(known) && geometry(known, bounds, c) && c.below == below) {
            double value = readValue(known, _role);
            if (value >= 0) return value;
        }
    }

    _label = nil;
    _scanAt = now + 0.45;
    std::vector<ClockCandidate> candidates;
    NSMutableArray<UIView *> *views = [NSMutableArray array];
    NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:board.window];
    int visited = 0;
    while (pending.count && ++visited <= 1400) {
        UIView *v = pending.lastObject;
        [pending removeLastObject];
        if (v == board || v.hidden || v.alpha < 0.05) continue;
        [pending addObjectsFromArray:v.subviews];
        ClockCandidate c{};
        if (!geometry(v, bounds, c)) continue;
        c.timerRole = clockRole(v);
        c.seconds = readValue(v, c.timerRole);
        if (c.seconds < 0) continue;
        candidates.push_back(c);
        [views addObject:v];
    }
    int selected = selectClock(candidates, side, int(player), flipped);
    if (selected < 0) return NoClock;
    _label = views[selected];
    _role = candidates[selected].timerRole;
    _scanAt = now + 2.5;
    return candidates[selected].seconds;
}
@end
