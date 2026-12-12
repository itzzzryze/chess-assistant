#pragma once
#import <UIKit/UIKit.h>

@interface CHNewGameQueue : NSObject
@property(nonatomic, weak) UIView *resultView;
@property(nonatomic, copy) void (^notice)(NSString *);
- (void)observePosition:(NSString *)fen inWindow:(UIWindow *)window;
- (void)pollAt:(NSTimeInterval)now enabled:(BOOL)enabled;
- (void)cancel;
@end
