#pragma once
#import <UIKit/UIKit.h>

BOOL CHIsGameResultHost(UIView *view);

@interface CHNewGameQueue : NSObject
@property(nonatomic, weak) UIView *resultView;
@property(nonatomic, copy) void (^notice)(NSString *);
@property(nonatomic, copy) void (^trace)(NSString *);
- (void)observePosition:(NSString *)fen inWindow:(UIWindow *)window;
- (void)pollAt:(NSTimeInterval)now enabled:(BOOL)enabled;
- (void)cancel;
- (void)pause;
@end
