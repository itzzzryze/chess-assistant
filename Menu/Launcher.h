#pragma once
#import <UIKit/UIKit.h>

// The launcher is interactive but never owns board or menu focus.
@interface CHLauncherWindow : UIWindow
@property(nonatomic, weak, readonly) UIButton *button;
@property(nonatomic, copy) void (^onHold)(void);
@property(nonatomic, copy) BOOL (^recoverPrivacy)(void);
- (void)installButton:(UIButton *)button;
- (void)showPremove:(NSString *)text opacity:(CGFloat)opacity;
- (void)moveButtonBy:(CGPoint)delta;
@end
