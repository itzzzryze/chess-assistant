#import "BoardHUD.h"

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
    {@"Critical", @"critical", @"!", 2, 0x8977c9},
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
    if (badge.superview != board) [board addSubview:badge];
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
    if (!window || board.bounds.size.width < 120) { [self removeFromSuperview]; return NO; }
    CGRect rect = [board convertRect:board.bounds toView:window];
    CGRect safe = UIEdgeInsetsInsetRect(window.bounds, window.safeAreaInsets);
    CGFloat width = MIN(156, MAX(108, floor(rect.size.width * .38)));
    CGRect box = CGRectMake(round(CGRectGetMidX(rect) - width/2), floor(CGRectGetMinY(rect))-25, width, 22);
    if (!CGRectContainsRect(safe, box)) box.origin.y = ceil(CGRectGetMaxY(rect)) + 3;
    if (!CGRectContainsRect(safe, box)) { [self removeFromSuperview]; return NO; }
    // Move out of clipped board containers. Keep the HUD below presented sheets.
    UIView *child = board;
    while (child.superview && child.superview != window &&
           !CGRectContainsRect(child.superview.bounds, [child.superview convertRect:box fromView:window]))
        child = child.superview;
    UIView *host = child.superview;
    if (!host) { [self removeFromSuperview]; return NO; }
    if (self.superview != host) [host insertSubview:self aboveSubview:child];
    self.frame = [host convertRect:box fromView:window];
    CGFloat labelWidth = MIN(58., MAX(42., ceil([text sizeWithAttributes:@{NSFontAttributeName:_score.font}].width)+8));
    _score.text = text;
    _score.frame = CGRectMake(3, 0, labelWidth, 22);
    _track.frame = CGRectMake(labelWidth + 5, 8, width - labelWidth - 14, 6);
    _white.frame = CGRectMake(0, 0, round(_track.bounds.size.width * MIN(1.,MAX(.0,white))), 6);
    self.accessibilityLabel = [@"White evaluation " stringByAppendingString:text];
    return YES;
}
@end
