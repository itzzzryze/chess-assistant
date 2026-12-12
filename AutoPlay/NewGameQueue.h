#pragma once
#import <UIKit/UIKit.h>

// Driven by the main-thread board poll. Only a new position after the
// previous result has closed can arm another automatic queue.
@interface CHNewGameQueue : NSObject
- (void)observePosition:(NSString *)fen inWindow:(UIWindow *)window;
- (void)pollAt:(NSTimeInterval)now enabled:(BOOL)enabled;
- (void)cancel;
@end
