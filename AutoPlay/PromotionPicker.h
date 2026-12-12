#pragma once
#import <UIKit/UIKit.h>

// Created before the pawn moves. A pre-existing grid cannot be a new picker.
@interface CHPromotionPicker : NSObject
- (instancetype)initWithWindow:(UIWindow *)window boardFrame:(CGRect)frame piece:(unichar)piece;
- (UIView *)choice;
@end
