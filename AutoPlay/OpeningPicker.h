#pragma once
#import <UIKit/UIKit.h>
#include "Repertoire.h"

using CHOpeningChoices = NSDictionary<NSString *, NSString *> *;

inline NSString *CHOpeningKey(autoplay::book::Slot slot) {
    return @[@"White", @"e4", @"d4", @"c4", @"Nf3", @"Unknown"][int(slot)];
}

inline const autoplay::book::Opening *CHOpening(CHOpeningChoices choices, autoplay::book::Slot slot) {
    NSString *value = choices[CHOpeningKey(slot)];
    return [value isKindOfClass:NSString.class] ? autoplay::book::find(slot, value.UTF8String) : nullptr;
}

@interface CHOpeningPicker : UIViewController
- (instancetype)initWithChoices:(CHOpeningChoices)choices
                          black:(BOOL)black
                         manual:(BOOL)manual
                          apply:(void (^)(CHOpeningChoices))apply;
@end
