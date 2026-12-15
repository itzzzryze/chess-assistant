#pragma once
#import <UIKit/UIKit.h>

@class CHScreenResult;
NSString *CHNewGameTime(NSString *title);
BOOL CHIsGameResultHost(UIView *view);

@interface CHNewGameQueue : NSObject
@property(nonatomic, weak) UIView *resultView;
@property(nonatomic) CGFloat bannerOpacity;
@property(nonatomic, strong) CHScreenResult *screenResult;
@property(nonatomic, copy) void (^notice)(NSString *);
@property(nonatomic, copy) void (^trace)(NSString *);
- (void)observePosition:(NSString *)fen inWindow:(UIWindow *)window;
- (void)pollAt:(NSTimeInterval)now enabled:(BOOL)enabled;
- (void)cancel;
- (void)pause;
@end
