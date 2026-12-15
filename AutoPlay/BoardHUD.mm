#import "BoardHUD.h"
#import "../Menu/CapturePrivacy.h"
#import "NewGameQueue.h"

@protocol CHResultLabels
- (UILabel *)headerTitleLabel;
- (UILabel *)popupTitleLabel;
- (UILabel *)titleLabel;
@end

namespace {
struct Grade {
    NSString *name, *asset, *symbol;
    int bundle;
    unsigned rgb;
};
// Namespaced catalog keys in the installed Chess.app. No artwork is bundled.
const Grade grades[] = {
    {@"Brilliant", @"brilliant", @"!!", 1, 0x1bada6},
    {@"Great", @"great-find", @"!", 2, 0x6496c7},
    {@"Best", @"best", @"★", 2, 0x82b64b},
    {@"Excellent", @"excellent", @"👍", 0, 0x82b64b},
    {@"Good", @"good", @"✓", 1, 0x86a666},
    {@"Book", @"book", @"B", 0, 0xab8962},
    {@"Forced", @"forced", @"→", 2, 0x96a1a9},
    {@"Inaccuracy", @"inaccuracy", @"?!", 3, 0xf3bd39},
    {@"Miss", @"miss", @"×", 2, 0xe58a54},
    {@"Mistake", @"mistake", @"?", 0, 0xf79541},
    {@"Blunder", @"blunder", @"??", 3, 0xe35452}
};
static_assert(sizeof(grades) / sizeof(*grades) == Q_COUNT);

UIImage *classification(int grade) {
    const Grade &g = grades[grade];
    NSString *framework = [NSString stringWithFormat:@"IconsBundle%02d.framework", g.bundle];
    NSString *path = [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:framework];
    NSBundle *bundle = path ? [NSBundle bundleWithPath:path] : nil;
    if (!bundle) return nil;
    NSString *key = [@"MoveClassifications/classification-" stringByAppendingString:g.asset];
    return [[UIImage imageNamed:key inBundle:bundle compatibleWithTraitCollection:nil]
            imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}
}

NSString *CHScoreText(double whitePawns, int whiteMate, BOOL percent, double whiteFraction) {
    if (whiteMate) return [NSString stringWithFormat:@"%@M%d", whiteMate > 0 ? @"" : @"−", abs(whiteMate)];
    if (percent) return [NSString stringWithFormat:@"%.0f%%", whiteFraction * 100];
    return [NSString stringWithFormat:@"%+.1f", fabs(whitePawns) < .05 ? 0. : whitePawns];
}

static NSString *resultKey(NSString *text) {
    if (!text.length || text.length > 128) return nil;
    return [[text.lowercaseString componentsSeparatedByCharactersInSet:
             NSCharacterSet.letterCharacterSet.invertedSet] componentsJoinedByString:@""];
}

NSString *CHOutcomeTitle(NSString *text, NSInteger player) {
    // VoiceOver can combine a title and reason in one accessibility element.
    NSString *key = resultKey([text componentsSeparatedByCharactersInSet:
        [NSCharacterSet characterSetWithCharactersInString:@"\n,"]].firstObject);
    if (!key.length) return nil;
    if ([@[@"duhastgewonnen", @"dugewinnst", @"youwon", @"youwin", @"victory"] containsObject:key]) return @"WIN";
    if ([@[@"duhastverloren", @"duverlierst", @"youlost", @"youlose", @"defeat"] containsObject:key]) return @"LOSS";
    if ([@[@"remis", @"unentschieden", @"draw", @"drawngame", @"gamedrawn"] containsObject:key]) return @"DRAW";
    if ([@[@"spielabgebrochen", @"partieabgebrochen", @"gameaborted", @"gamecancelled", @"gamecanceled"] containsObject:key])
        return @"ABORT";
    if (player != 0 && player != 1) return nil;
    if ([@[@"weißgewinnt", @"weissgewinnt", @"whitewins", @"whitewon"] containsObject:key])
        return player == 0 ? @"WIN" : @"LOSS";
    if ([@[@"schwarzgewinnt", @"blackwins", @"blackwon"] containsObject:key])
        return player == 1 ? @"WIN" : @"LOSS";
    return nil;
}

static NSString *viewText(UIView *v) {
    if ([v isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)v;
        return label.text.length ? label.text : label.attributedText.length ? label.attributedText.string : label.accessibilityLabel;
    }
    if ([v isKindOfClass:UIButton.class]) {
        UIButton *button = (UIButton *)v;
        return button.currentTitle ?: button.currentAttributedTitle.string ?: button.accessibilityLabel;
    }
    return v.isAccessibilityElement ? v.accessibilityLabel : nil;
}

// Some game-over sheets are hosted by a different view class or window.
// Find their common container from the visible title and a result-specific
// action. A lone "Draw" control or a history row is not a game result.
UIView *CHFindResultDialog(UIWindow *window, NSInteger player) {
    if (!window || window.hidden || window.alpha < .05) return nil;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:window];
    UIView *heading = nil, *action = nil, *timed = nil;
    BOOL aborted = NO;
    for (int count = 0; stack.count && count < 3500; ++count) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if (v.hidden || v.alpha < .05) continue;
        // Our own "New 3+2 in 3 s" overlay is not a game action.
        if ([v.accessibilityIdentifier isEqual:@"AutoNewGameCancel"]) continue;
        BOOL host = CHIsGameResultHost(v) ||
                    ([v respondsToSelector:@selector(headerTitleLabel)] &&
                     [v respondsToSelector:NSSelectorFromString(@"createNewGameButton")]);
        if (host && CGRectIntersectsRect(window.bounds, [v convertRect:v.bounds toView:window])) return v;
        if ([NSStringFromClass(v.class) containsString:@"WebView"]) continue;
        [stack addObjectsFromArray:v.subviews];
        NSString *text = viewText(v);
        if (!text.length || text.length > 128) continue;
        NSString *key = resultKey(text);
        if (!key.length || !CGRectIntersectsRect(window.bounds, [v convertRect:v.bounds toView:window])) continue;
        if ([key isEqual:@"revanche"] || [key isEqual:@"rematch"] ||
            [key isEqual:@"partieanalyse"] || [key isEqual:@"gamereview"]) action = v;
        if (CHNewGameTime(text)) timed = v;
        if (!heading && !(v.accessibilityTraits & UIAccessibilityTraitButton) &&
            ![v isKindOfClass:UIControl.class] && ![v.superview isKindOfClass:UIControl.class]) {
            NSString *title = CHOutcomeTitle(text, player);
            if (title) { heading = v; aborted = [title isEqual:@"ABORT"]; }
        }
    }
    UIView *anchor = action ?: (aborted ? timed : nil);
    if (!heading || !anchor || CGRectGetMidY([heading convertRect:heading.bounds toView:window]) >=
        CGRectGetMidY([anchor convertRect:anchor.bounds toView:window])) return nil;
    for (UIView *parent = heading.superview; parent && parent != window; parent = parent.superview)
        if ([anchor isDescendantOfView:parent] && (!timed || [timed isDescendantOfView:parent])) return parent;
    return nil;
}

NSString *CHResultText(UIView *dialog, NSInteger player) {
    if (!dialog || dialog.hidden || dialog.alpha < .05) return nil;
    // Prefer the host's own header. A score or a coach message is never a result.
    id<CHResultLabels> labels = (id<CHResultLabels>)dialog;
    UILabel *header = [dialog respondsToSelector:@selector(headerTitleLabel)] ? labels.headerTitleLabel : nil;
    UILabel *popup = [dialog respondsToSelector:@selector(popupTitleLabel)] ? labels.popupTitleLabel : nil;
    UILabel *live = [dialog respondsToSelector:@selector(titleLabel)] ? labels.titleLabel : nil;
    UILabel *titles[] = {header, popup, live};
    for (UILabel *label : titles) {
        if (![label isKindOfClass:UILabel.class] || label.hidden) continue;
        NSString *result = CHOutcomeTitle(viewText(label), player);
        if (result) return result;
    }
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:dialog];
    for (int count = 0; stack.count && count < 3500; ++count) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if (v.hidden || v.alpha < .05 || [v isKindOfClass:UIControl.class] ||
            [NSStringFromClass(v.class) containsString:@"WebView"]) continue;
        if (!(v.accessibilityTraits & UIAccessibilityTraitButton)) {
            NSString *result = CHOutcomeTitle(viewText(v), player);
            if (result) return result;
        }
        [stack addObjectsFromArray:v.subviews];
    }
    return nil;
}

NSString *qName(int grade) { return grades[grade].name; }
UIColor *qColor(int grade) {
    unsigned c = grades[grade].rgb;
    return [UIColor colorWithRed:(c >> 16)/255. green:((c >> 8)&255)/255. blue:(c&255)/255. alpha:1];
}

UIView *CHGradeBadge(int grade, CGFloat size) {
    UIImage *icon = classification(grade);
    UIView *badge;
    if (icon) {
        badge = [[UIImageView alloc] initWithImage:icon];
        badge.contentMode = UIViewContentModeScaleAspectFit;
    } else {
        UILabel *fallback = [UILabel new];
        fallback.textAlignment = NSTextAlignmentCenter;
        fallback.textColor = UIColor.whiteColor;
        fallback.font = [UIFont systemFontOfSize:size * .59 weight:UIFontWeightHeavy];
        fallback.text = grades[grade].symbol;
        fallback.backgroundColor = qColor(grade);
        fallback.layer.cornerRadius = size / 2;
        fallback.clipsToBounds = YES;
        badge = fallback;
    }
    badge.frame = CGRectMake(0, 0, size, size);
    badge.userInteractionEnabled = NO;
    badge.isAccessibilityElement = YES;
    badge.accessibilityLabel = qName(grade);
    return badge;
}

void CHPlaceBadge(UIView *badge, UIView *board, int square, BOOL flipped) {
    if (!badge || !board || square < 0 || square > 63) return;
    CGRect b = board.bounds;
    CGFloat cell = CGRectGetWidth(b)/8;
    CGFloat diameter = MIN(32., MAX(17., round(cell * .46)));
    int col = flipped ? 7 - square % 8 : square % 8;
    int row = flipped ? square / 8 : 7 - square / 8;
    CGFloat x = CGRectGetMinX(b) + (col + 1) * cell - diameter * .68;
    CGFloat y = CGRectGetMinY(b) + row * CGRectGetHeight(b)/8 - diameter * .32;
    badge.frame = CGRectMake(round(MIN(x, CGRectGetMaxX(b) - diameter - 1)),
                             round(MAX(y, CGRectGetMinY(b) + 1)), diameter, diameter);
    badge.layer.cornerRadius = diameter/2;
    badge.layer.borderColor = [UIColor colorWithWhite:1 alpha:.94].CGColor;
    badge.layer.borderWidth = 1;
    badge.layer.zPosition = 10003;
    UIView *content = CHOverlayContent(board, CHOverlaySlot::Board);
    if (badge.superview != content) [content addSubview:badge];
}

@implementation CHScoreStrip {
    UILabel *_score;
    UIView *_track, *_white;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = YES;
        self.backgroundColor = [UIColor colorWithWhite:.095 alpha:1];
        self.layer.cornerRadius = 11;
        self.layer.borderColor = [UIColor colorWithWhite:1 alpha:.26].CGColor;
        self.layer.borderWidth = .75;
        _score = [UILabel new];
        _score.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightBold];
        _score.textColor = UIColor.whiteColor;
        _score.textAlignment = NSTextAlignmentCenter;
        _score.adjustsFontSizeToFitWidth = YES;
        _score.minimumScaleFactor = .75;
        [self addSubview:_score];
        _track = [UIView new];
        _track.backgroundColor = [UIColor colorWithWhite:.29 alpha:1];
        _track.clipsToBounds = YES;
        _track.layer.cornerRadius = 3;
        [self addSubview:_track];
        _white = [UIView new];
        _white.backgroundColor = UIColor.whiteColor;
        [_track addSubview:_white];
    }
    return self;
}

- (BOOL)placeAbove:(UIView *)board fraction:(double)white text:(NSString *)text {
    UIWindow *window = board.window;
    if (!window || board.bounds.size.width < 120) { CHRemoveSingleOverlay(self); return NO; }
    CGRect rect = [board convertRect:board.bounds toView:window];
    CGRect safe = UIEdgeInsetsInsetRect(window.bounds, window.safeAreaInsets);
    CGFloat width = MIN(156, MAX(108, floor(rect.size.width * .38)));
    CGRect box = CGRectMake(round(CGRectGetMidX(rect) - width/2), floor(CGRectGetMinY(rect))-25, width, 22);
    if (!CGRectContainsRect(safe, box)) box.origin.y = ceil(CGRectGetMaxY(rect)) + 3;
    if (!CGRectContainsRect(safe, box)) { CHRemoveSingleOverlay(self); return NO; }
    // Move out of clipped board containers. Keep the HUD below presented sheets.
    UIView *child = board;
    while (child.superview && child.superview != window &&
           !CGRectContainsRect(child.superview.bounds, [child.superview convertRect:box fromView:window]))
        child = child.superview;
    UIView *host = child.superview;
    if (!host) { CHRemoveSingleOverlay(self); return NO; }
    UIView *content = CHOverlayContent(host, CHOverlaySlot::Score, child);
    if (self.superview != content) {
        CHRemoveSingleOverlay(self);
        [content addSubview:self];
    }
    self.frame = [content convertRect:box fromView:window];
    CGFloat labelWidth = MIN(58., MAX(42., ceil([text sizeWithAttributes:@{NSFontAttributeName:_score.font}].width)+8));
    _score.text = text;
    _score.frame = CGRectMake(3, 0, labelWidth, 22);
    _track.frame = CGRectMake(labelWidth + 5, 8, width - labelWidth - 14, 6);
    _white.frame = CGRectMake(0, 0, round(_track.bounds.size.width * MIN(1.,MAX(.0,white))), 6);
    self.accessibilityLabel = [@"White evaluation " stringByAppendingString:text];
    return YES;
}
@end
