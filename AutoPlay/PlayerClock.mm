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

bool namedClock(UIView *view) {
    return clockHint(NSStringFromClass(view.class)) || clockHint(view.accessibilityIdentifier);
}

bool clockRole(UIView *view) {
    UIView *v = view;
    for (int i = 0; v && i < 3; ++i, v = v.superview)
        if (namedClock(v)) return true;
    return false;
}

double timeValue(NSString *text, bool allowBare) {
    if (![text isKindOfClass:NSString.class] || !text.length || text.length > 40) return NoClock;
    // Arabic-Indic digits, bidi marks and spaced colons occur in localized clocks.
    char buf[40];
    size_t n = 0;
    bool gap = false;
    for (NSUInteger i = 0; i < text.length; ++i) {
        unichar c = [text characterAtIndex:i];
        if ((c >= 0x2066 && c <= 0x2069) || c == 0x200e || c == 0x200f || c == 0x061c) continue;
        if (c == ' ' || c == 0xa0 || c == 0x2009 || c == 0x202f) { gap = true; continue; }
        if (c >= 0x0660 && c <= 0x0669) c = '0' + c - 0x0660;
        if (c >= 0x06f0 && c <= 0x06f9) c = '0' + c - 0x06f0;
        if (c >= 0xff10 && c <= 0xff19) c = '0' + c - 0xff10;
        if (c == 0x2236 || c == 0xff1a) c = ':';
        if (c == 0x066b || c == 0xff0e) c = '.';
        if (c > 127 || (gap && n && buf[n - 1] != ':' && c != ':' && c != 's')) return NoClock;
        buf[n++] = char(c);
        gap = false;
    }
    const std::string_view field(buf, n);
    double value = parseClock(field, allowBare);
    // A paired clock can switch from 0:10 to 9.9 on a new label. An unmarked
    // decimal is still subject to the same location and pairing checks.
    if (!allowBare && value < 0 && field.find_first_of(".,") != field.npos) {
        double seconds = parseClock(field, true);
        if (seconds >= 0 && seconds < 10) return seconds;
    }
    return value;
}

double accessibleTime(NSString *text, bool allowBare) {
    if (![text isKindOfClass:NSString.class] || !text.length || text.length > 96) return NoClock;
    double seconds = timeValue(text, allowBare);
    if (seconds >= 0) return seconds;
    const char *spoken = text.lowercaseString.UTF8String;
    return spoken ? spokenClock(spoken) : NoClock;
}

struct ClockPart {
    CGRect rect;
    NSString *text;
};

// A clock can draw minutes, separator, seconds and tenths independently.
// Combine just one tightly aligned row, in screen order. A timer wrapper
// containing two distinct clocks, a rating or a name will fail this parse.
double joinedTime(UIView *view, bool role) {
    std::vector<ClockPart> parts;
    auto add = [&](CGRect rect, NSString *text) {
        if (text.length && text.length <= 16 && !CGRectIsEmpty(rect) && CGRectIntersectsRect(view.bounds, rect))
            parts.push_back({rect, text});
    };
    if (view.subviews.count >= 2 && view.subviews.count <= 12) {
        for (UIView *v in view.subviews) {
            if (![v isKindOfClass:UILabel.class] || v.hidden || v.alpha < 0.05) continue;
            add([v convertRect:v.bounds toView:view], ((UILabel *)v).text);
        }
    }
    if (role && parts.empty() && view.layer.sublayers.count <= 12) {
        for (CALayer *layer in view.layer.sublayers) {
            if (![layer isKindOfClass:CATextLayer.class] || layer.hidden || layer.opacity < .05) continue;
            id value = ((CATextLayer *)layer).string;
            if ([value isKindOfClass:NSAttributedString.class]) value = [value string];
            if ([value isKindOfClass:NSString.class]) add(layer.frame, value);
        }
        if (parts.size() == 1) return timeValue(parts[0].text, true);
    }
    if (parts.size() < 2) return NoClock;
    std::sort(parts.begin(), parts.end(), [](const auto& a, const auto& b) {
        return CGRectGetMinX(a.rect) < CGRectGetMinX(b.rect);
    });
    NSMutableString *text = [NSMutableString string];
    CGRect last = parts.front().rect;
    for (const auto& part : parts) {
        if (text.length) {
            const CGFloat height = MAX(CGRectGetHeight(last), CGRectGetHeight(part.rect));
            const CGFloat gap = CGRectGetMinX(part.rect) - CGRectGetMaxX(last);
            if (gap < -3 || gap > 0.6 * height || fabs(CGRectGetMidY(last) - CGRectGetMidY(part.rect)) > 0.5 * height)
                return NoClock;
        }
        [text appendString:part.text];
        last = part.rect;
    }
    // Never concatenate isolated numbers like a player's rating and score.
    if ([text rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@":.,∶：٫．"]].location == NSNotFound)
        return NoClock;
    return timeValue(text, role);
}

double readValue(UIView *view, bool role, bool trusted = false) {
    const bool bare = trusted || (role && (view.superview.subviews.count <= 1 || namedClock(view)));
    if ([view isKindOfClass:UILabel.class]) {
        double seconds = timeValue(((UILabel *)view).text, bare);
        if (seconds >= 0) return seconds;
    } else {
        double seconds = joinedTime(view, role);
        if (seconds >= 0) return seconds;
    }
    if (!role) return NoClock;
    double seconds = accessibleTime(view.accessibilityValue, bare);
    if (seconds >= 0) return seconds;
    return accessibleTime(view.accessibilityLabel, bare);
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
    double _scanAt, _missUntil;
    ClockSide _source;
}
- (void)reset {
    _label = nil;
    _board = nil;
    _scanAt = _missUntil = 0;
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
    if (!known && now < _missUntil) return NoClock;
    if (known && now < _scanAt) {
        ClockCandidate c{};
        if (known.window == board.window && visible(known) && geometry(known, bounds, c) && c.below == below) {
            double value = readValue(known, _role, true);
            if (value >= 0) return value;
        }
    }

    _label = nil;
    _missUntil = now + 0.35;
    std::vector<ClockCandidate> candidates;
    NSMutableArray<UIView *> *views = [NSMutableArray array];
    NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:board.window];
    int visited = 0;
    while (pending.count && ++visited <= 1400) {
        UIView *v = pending.lastObject;
        [pending removeLastObject];
        if (v == board || v.hidden || v.alpha < 0.05) continue;
        ClockCandidate c{};
        if (!geometry(v, bounds, c)) {
            [pending addObjectsFromArray:v.subviews];
            continue;
        }
        c.timerRole = clockRole(v);
        c.seconds = readValue(v, c.timerRole, v == known);
        if (c.seconds < 0) {
            [pending addObjectsFromArray:v.subviews];
            continue;
        }
        // Once a complete timer is recognized, its individual digits must
        // never compete with it as independent clock candidates.
        candidates.push_back(c);
        [views addObject:v];
    }
    int selected = selectClock(candidates, side, int(player), flipped);
    if (selected < 0) return NoClock;
    _label = views[selected];
    _role = candidates[selected].timerRole;
    _missUntil = 0;
    _scanAt = now + 2.5;
    return candidates[selected].seconds;
}
@end
