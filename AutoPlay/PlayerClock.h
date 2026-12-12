#pragma once
#import <UIKit/UIKit.h>
#include "Clock.h"

@interface CHPlayerClock : NSObject
@property(nonatomic, readonly) BOOL below;
- (double)readBoard:(UIView *)board player:(NSInteger)player flipped:(BOOL)flipped side:(autoplay::ClockSide)side;
- (void)reset;
@end
