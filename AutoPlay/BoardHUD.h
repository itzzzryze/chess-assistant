#pragma once
#import <UIKit/UIKit.h>

#include "MoveGrade.h"
NSString *qName(int grade);
UIColor *qColor(int grade);
UIView *CHGradeBadge(int grade, CGFloat size);
void CHPlaceBadge(UIView *badge, UIView *board, int square, BOOL flipped);
NSString *CHScoreText(double whitePawns, int whiteMate, BOOL percent, double whiteFraction);
NSString *CHOutcomeTitle(NSString *text, NSInteger player);
NSString *CHResultText(UIView *dialog, NSInteger player);
UIView *CHFindResultDialog(UIWindow *window, NSInteger player);

@interface CHScoreStrip : UIView
- (BOOL)placeAbove:(UIView *)board fraction:(double)white text:(NSString *)text;
@end
