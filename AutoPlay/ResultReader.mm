#import "ResultReader.h"
#import "BoardHUD.h"
#import "NewGameQueue.h"
#import <Vision/Vision.h>

@implementation CHResultLine
@end

@implementation CHScreenResult
- (BOOL)stillVisible {
    UIWindow *w = _host.window;
    if (!w || w.hidden || !_button || _button.window != w || _button.hidden ||
        !_button.userInteractionEnabled || _button.alpha < .05) return NO;
    if ([_button isKindOfClass:UIControl.class] && !((UIControl *)_button).enabled) return NO;
    if (_element && (_element.accessibilityTraits & UIAccessibilityTraitNotEnabled)) return NO;
    if (_element && ![CHNewGameTime(_element.accessibilityLabel) isEqual:_time]) return NO;
    for (UIWindow *other in w.windowScene.windows) {
        if (other == w || other.hidden || other.alpha < .05 ||
            (other.windowLevel <= w.windowLevel && !other.isKeyWindow)) continue;
        if ([other hitTest:[other convertPoint:_center fromWindow:w] withEvent:nil]) return NO;
    }
    return [[w hitTest:_center withEvent:nil] isDescendantOfView:_button];
}
@end

// Require a header above a matched pair of actions. In particular, never
// select the ad, the left-hand Rematch button or a lobby time-control tile.
CHScreenResult *CHMatchResult(NSArray<CHResultLine *> *lines, CGSize size, NSInteger player) {
    CHResultLine *heading = nil, *next = nil, *rematch = nil, *review = nil;
    NSString *outcome = nil, *time = nil;
    for (CHResultLine *line in lines) {
        CGRect f = line.frame;
        if (!line.text.length || CGRectIsEmpty(f) || !CGRectContainsPoint((CGRect){CGPointZero,size},
            CGPointMake(CGRectGetMidX(f), CGRectGetMidY(f)))) continue;
        NSString *s = [line.text.lowercaseString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *title = CHOutcomeTitle(s, player);
        if (title && CGRectGetMidY(f) < size.height * .56) {
            if (outcome && ![outcome isEqual:title]) return nil;
            outcome = title;
            heading = line;
        }
        if ([s isEqual:@"revanche"] || [s isEqual:@"rematch"]) rematch = line;
        if ([s isEqual:@"partie-analyse"] || [s isEqual:@"game review"]) review = line;
        NSString *clock = CHNewGameTime(s);
        if (!clock) continue;
        if (next && (![clock isEqual:time] || fabs(CGRectGetMidY(next.frame)-CGRectGetMidY(f)) > 8 ||
                     fabs(CGRectGetMidX(next.frame)-CGRectGetMidX(f)) > 8)) return nil;
        time = clock;
        if (!next || (line.element.accessibilityTraits & UIAccessibilityTraitButton)) next = line;
    }
    if (!heading || !next || CGRectGetMidY(heading.frame) >= CGRectGetMidY(next.frame)) return nil;
    CGFloat x = CGRectGetMidX(next.frame), y = CGRectGetMidY(next.frame);
    if ([outcome isEqual:@"ABORT"]) {
        if (fabs(x - size.width/2) > .2 * size.width || y - CGRectGetMidY(heading.frame) > .26 * size.height) return nil;
    } else {
        if (!rematch || x <= size.width/2 || CGRectGetMidX(rematch.frame) >= size.width/2 ||
            fabs(CGRectGetMidY(rematch.frame)-y) > MAX(12., CGRectGetHeight(next.frame) * .55)) return nil;
        if (review && CGRectGetMidY(review.frame) >= y) return nil;
    }
    CHScreenResult *result = [CHScreenResult new];
    result.time = time;
    result.outcome = outcome;
    result.center = CGPointMake(x, y);
    result.element = next.element;
    return result;
}

static CHScreenResult *resolve(UIWindow *window, CHScreenResult *result) {
    if (!result || !window || window.hidden) return nil;
    UIView *hit = [window hitTest:result.center withEvent:nil];
    if (!hit || hit == window) return nil;
    result.host = window.rootViewController.view.window == window ? window.rootViewController.view : hit;
    result.button = hit;
    for (UIView *v = hit; v && v != window; v = v.superview) {
        if ([NSStringFromClass(v.class) containsString:@"WebView"]) return nil;
        if ([v isKindOfClass:UIControl.class]) {
            // A disabled control or an unrelated ad must never receive this action.
            NSString *label = v.accessibilityLabel;
            NSString *buttonTitle = [v isKindOfClass:UIButton.class] ? ((UIButton *)v).currentTitle : nil;
            if (label.length && ![CHNewGameTime(label) isEqual:result.time] &&
                ![CHNewGameTime(buttonTitle) isEqual:result.time]) return nil;
            result.button = v;
            break;
        }
    }
    result.readAt = NSProcessInfo.processInfo.systemUptime;
    return result;
}

static NSArray<CHResultLine *> *accessibleLines(UIWindow *window) {
    if (window.hidden || window.alpha < .05) return nil;
    NSMutableArray *lines = [NSMutableArray array];
    NSMutableArray *stack = [NSMutableArray arrayWithObject:window];
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (int i = 0; stack.count && i < 2500; ++i) {
        NSObject *item = stack.lastObject;
        [stack removeLastObject];
        if ([seen containsObject:item]) continue;
        [seen addObject:item];
        UIView *v = [item isKindOfClass:UIView.class] ? (UIView *)item : nil;
        if (v && [v.accessibilityIdentifier isEqual:@"AutoNewGameCancel"]) continue;
        if (v && (v.hidden || v.alpha < .05 || v.accessibilityElementsHidden ||
                  [NSStringFromClass(v.class) containsString:@"WebView"])) continue;
        if (v) [stack addObjectsFromArray:v.subviews];
        NSArray *children = item.accessibilityElements;
        if (children.count && children.count < 500) [stack addObjectsFromArray:children];
        else if ([NSStringFromClass(item.class) containsString:@"Hosting"]) {
            NSInteger count = item.accessibilityElementCount;
            if (count > 0 && count < 500)
                for (NSInteger j = 0; j < count; ++j) {
                    id child = [item accessibilityElementAtIndex:j];
                    if (child) [stack addObject:child];
                }
        }
        NSString *text = item.accessibilityLabel;
        if (!text.length || text.length > 128) continue;
        CHResultLine *line = [CHResultLine new];
        line.text = text;
        line.element = item;
        line.frame = v ? [v convertRect:v.bounds toView:window] :
                         [window convertRect:item.accessibilityFrame fromCoordinateSpace:window.screen.coordinateSpace];
        // Virtual buttons can expose only a container-relative frame when
        // VoiceOver is off. Convert from the owning view, including scroll.
        if ([item isKindOfClass:UIAccessibilityElement.class]) {
            auto element = (UIAccessibilityElement *)item;
            UIView *owner = element.accessibilityContainer;
            CGRect frame = element.accessibilityFrameInContainerSpace;
            if ([owner isKindOfClass:UIView.class] && owner.window == window && !CGRectIsEmpty(frame))
                line.frame = [owner convertRect:frame toView:window];
        }
        [lines addObject:line];
    }
    return lines;
}

CHScreenResult *CHAccessibleResult(UIWindow *window, NSInteger player) {
    return resolve(window, CHMatchResult(accessibleLines(window), window.bounds.size, player));
}

CHScreenResult *CHRenderedResult(UIWindow *window, NSArray<CHResultLine *> *lines, NSInteger player) {
    CHScreenResult *result=resolve(window,CHMatchResult(lines,window.bounds.size,player));
    if (!result || [result.button isKindOfClass:UIControl.class]) return result;
    // Some live sheets expose the timed action but not the outcome or
    // Rematch label. Combine the recognized layout with that virtual button.
    @try {
        for (CHResultLine *line in accessibleLines(window)) {
            if (!CGRectContainsPoint(line.frame,result.center) ||
                ![CHNewGameTime(line.text) isEqual:result.time]) continue;
            if (line.element.accessibilityTraits & UIAccessibilityTraitNotEnabled) return nil;
            result.element=line.element;
            if (line.element.accessibilityTraits & UIAccessibilityTraitButton) break;
        }
    } @catch (NSException *exception) {
        return nil;
    }
    return result;
}

// In-memory, on-device OCR only. Capture the host window without the
// assistant overlay. Discard frames if the app leaves the foreground.
void CHReadResultImage(UIWindow *window, NSInteger player, void (^done)(CHScreenResult *)) {
    CGSize size = window.bounds.size;
    if (window.hidden || size.width < 200 || size.height < 200) { done(nil); return; }
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = MIN(2., 900./size.width);
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    NSTimeInterval captured=NSProcessInfo.processInfo.systemUptime;
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:NO];
        // Vision can split "New 3+2 in 3 s" into two lines and report
        // a second time control. Exclude our own overlay in the OCR copy.
        for (UIView *v in window.subviews) {
            if (![v.accessibilityIdentifier isEqual:@"AutoNewGameCancel"]) continue;
            [UIColor.blackColor setFill];
            [context fillRect:v.frame];
        }
    }];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            VNRecognizeTextRequest *request = [VNRecognizeTextRequest new];
            request.recognitionLevel = VNRequestTextRecognitionLevelAccurate;
            request.usesLanguageCorrection = NO;
            request.recognitionLanguages = @[@"en-US", @"de-DE"];
            request.minimumTextHeight = .011;
            VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:image.CGImage options:@{}];
            NSMutableArray *lines = [NSMutableArray array];
            if ([handler performRequests:@[request] error:nil]) {
                for (VNRecognizedTextObservation *o in request.results) {
                    VNRecognizedText *candidate = [o topCandidates:1].firstObject;
                    if (candidate.confidence < .55) continue;
                    CHResultLine *line = [CHResultLine new];
                    line.text = candidate.string;
                    CGRect b = o.boundingBox;
                    line.frame = CGRectMake(b.origin.x*size.width, (1-CGRectGetMaxY(b))*size.height,
                                            b.size.width*size.width, b.size.height*size.height);
                    [lines addObject:line];
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
                    !CGSizeEqualToSize(window.bounds.size, size)) { done(nil); return; }
                CHScreenResult *result=CHRenderedResult(window,lines,player);
                result.readAt=captured;
                done(result);
            });
        }
    });
}
