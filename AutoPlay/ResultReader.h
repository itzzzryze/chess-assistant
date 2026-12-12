#pragma once
#import <UIKit/UIKit.h>

// A result sheet may be a single rendered view with logical accessibility
// children rather than individual UILabel and UIButton subviews.
@interface CHResultLine : NSObject
@property(nonatomic, copy) NSString *text;
@property(nonatomic) CGRect frame;
@property(nonatomic, strong) NSObject *element;
@end

@interface CHScreenResult : NSObject
@property(nonatomic, copy) NSString *outcome, *time;
@property(nonatomic, weak) UIView *host, *button;
@property(nonatomic, strong) NSObject *element;
@property(nonatomic) CGPoint center;
@property(nonatomic) NSTimeInterval readAt;
- (BOOL)stillVisible;
@end

CHScreenResult *CHMatchResult(NSArray<CHResultLine *> *lines, CGSize size, NSInteger player);
CHScreenResult *CHRenderedResult(UIWindow *window, NSArray<CHResultLine *> *lines, NSInteger player);
CHScreenResult *CHAccessibleResult(UIWindow *window, NSInteger player);
void CHReadResultImage(UIWindow *window, NSInteger player, void (^done)(CHScreenResult *result));
