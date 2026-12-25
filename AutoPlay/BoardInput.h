#pragma once
#import <UIKit/UIKit.h>
#include "Tempo.h"
#include "BoardGeometry.h"

static inline autoplay::BoardFrame CHBoardFrame(UIView *board) {
    CGRect r = [board convertRect:board.bounds toView:board.window];
    return {r.origin.x, r.origin.y, r.size.width, r.size.height};
}

static inline BOOL CHBoardWindowReady(UIWindow *window) {
    UIWindowScene *scene = window.windowScene;
    return window && (!scene || (scene.activationState == UISceneActivationStateForegroundActive &&
                                 (!scene.keyWindow || scene.keyWindow == window)));
}

// Only for a verified rendered control with no UIControl action.
BOOL CHTapResultView(UIView *view, CGPoint windowPoint);

typedef NS_ENUM(NSInteger, CHGestureResult) {
    CHGestureStopped, CHGestureCovered, CHGestureUnconfirmed, CHGesturePromotion, CHGestureFailed,
    CHGestureLayout
};

// Owns exactly one move's touch sequence. The position owner cancels this
// object on any turn change, manual interaction, pause or replacement board.
@interface CHBoardInput : NSObject
@property(nonatomic, readonly) BOOL retried;
@property(nonatomic, readonly) BOOL draggingPiece;
@property(nonatomic, readonly) NSTimeInterval deliveredAt;
@property(nonatomic) autoplay::GestureTiming timing;
@property(nonatomic, copy) BOOL (^canContinue)(void);
@property(nonatomic, copy) BOOL (^refreshPosition)(void);
@property(nonatomic, copy) void (^awaitingBoard)(void);
// A queued gesture leaves the board unchanged until the opponent moves.
// Report delivery once without starting normal move confirmation or retry.
@property(nonatomic, copy) void (^premoveSent)(void);
@property(nonatomic, copy) void (^finished)(CHGestureResult);
- (instancetype)initWithBoard:(UIView *)board move:(NSString *)move
                       flipped:(BOOL)flipped input:(autoplay::Input)input;
- (void)start;
- (void)observeUnchanged;
- (void)cancel;
@end
