#pragma once
#import "AutoPlayer.h"

@interface CHAutoPlayPanel : UIStackView
- (instancetype)initWithPlayer:(CHAutoPlayer *)player dismiss:(void (^)(void))dismiss;
@property(nonatomic, copy) void (^analysisChanged)(void);
@end
