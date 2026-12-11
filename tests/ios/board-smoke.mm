#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include "AutoPlaySequence.h"
#include <atomic>

static NSString *gLastFen, *gOpponentFen, *gPendingFen;
static UIView *gDrawBoard, *gBotBoard, *gBoardView, *gPuzzleBoard;
static BOOL gEnabled = YES, gAutoPlay = YES, gPuzzleCtx, gAutoPlayJitterEnabled, gAutoPlaySecondBest;
static int gMyColor, gForcedFlip, gAutoPlaySecondBestPct;
static double gAutoPlayDelay, gAutoPlayJitterRange;
#define CH_ACCENT UIColor.greenColor
static void dbg(NSString *text) { NSLog(@"%@", text); }
static void showQualityToast(NSString *text, UIColor *) { dbg(text); }
#include "board-input.inc"

@interface TestBoard : UIView
@property(nonatomic, strong) NSMutableArray<UITouch *> *contacts;
@property(nonatomic) NSInteger releases;
@property(nonatomic) NSInteger moves;
@property(nonatomic) BOOL dragOnly;
@property(nonatomic) BOOL pauseAfterSelection;
@property(nonatomic) CGPoint previous;
@end

@implementation TestBoard
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = touches.anyObject;
    NSCAssert(touch.phase == UITouchPhaseBegan && touch.view == self, @"Incorrect touch target");
    NSCAssert([[event touchesForWindow:self.window] containsObject:touch], @"Event lost the finger");
    NSCAssert(![_contacts containsObject:touch], @"Tap reused a contact");
    _previous = [touch locationInView:self];
    CGPoint square = _contacts.count == 1 ? CGPointMake(180, 180) : CGPointMake(180, 260);
    if (gForcedFlip) square.x = 140;
    NSCAssert(CGPointEqualToPoint(square, _previous), @"Unexpected board coordinate %@", NSStringFromCGPoint(_previous));
    [_contacts addObject:touch];
    // Selection redraws the square before the tap ends.
    UIView *highlight = [[UIView alloc] initWithFrame:CGRectMake(_previous.x - 8, _previous.y - 8, 16, 16)];
    [self addSubview:highlight];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = touches.anyObject;
    NSCAssert(touch == _contacts.lastObject && touch.phase == UITouchPhaseMoved, @"Drag lost contact");
    NSCAssert(CGPointEqualToPoint(_previous, [touch previousLocationInView:self]), @"Drag jumped");
    _previous = [touch locationInView:self];
    ++_moves;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = touches.anyObject;
    NSCAssert(touch.phase == UITouchPhaseEnded && touch == _contacts.lastObject, @"Wrong release target");
    [self.subviews.lastObject removeFromSuperview];
    ++_releases;
    if (_releases == 1 && _pauseAfterSelection) {
        dispatch_async(dispatch_get_main_queue(), ^{ gEnabled = NO; });
    } else if (_releases == 2 && _dragOnly) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [gAutoMove observePosition:gLastFen];
        });
    } else if (_releases >= 2) {
        NSCAssert(CGPointEqualToPoint([touch locationInView:self], CGPointMake(gForcedFlip ? 140 : 180, 180)), @"Missed destination");
        [gAutoMove observePosition:@"updated"];
    }
}
@end

@interface TestDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@end
@implementation TestDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    return YES;
}
- (void)applicationDidBecomeActive:(UIApplication *)app {
    static BOOL started;
    if (started) return;
    started = YES;
    [self play:NO pause:NO];
}
- (void)play:(BOOL)flipped pause:(BOOL)pause {
    TestBoard *board = [[TestBoard alloc] initWithFrame:CGRectMake(12, 100, 320, 320)];
    board.contacts = [NSMutableArray array];
    board.dragOnly = flipped;
    board.pauseAfterSelection = pause;
    [self.window.rootViewController.view addSubview:board];
    gDrawBoard = board;
    gMyColor = gForcedFlip = flipped;
    gLastFen = flipped ? @"position b" : @"position w";
    tryAutoPlay(flipped ? @"e7e5" : @"e2e4", nil, gLastFen, board);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2000 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        NSCAssert(board.releases == (pause ? 1 : (flipped ? 3 : 2)), @"Incorrect tap count %ld", (long)board.releases);
        NSCAssert(board.moves == (flipped ? 4 : 0), @"Incorrect drag count");
        NSCAssert(!gAutoMove, @"Move still pending");
        [board removeFromSuperview];
        if (pause) {
            NSCAssert(board.contacts.count == 1 && !gEnabled, @"Tapped after pause");
        }
        if (!flipped && !pause) [self play:YES pause:NO];
        else if (flipped) [self play:NO pause:YES];
        else {
            NSString *file = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/result"];
            [@"PASS" writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }
    });
}
@end
int main(int argc, char **argv) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(TestDelegate.class));
    }
}
