#pragma once
#include "gui/gui.hpp"
#include "gui/framework/anim.hpp"
#include "gui/framework/fonts/fonts.hpp"
#import "Motion.h"
#import "../AutoPlay/OpeningChoices.h"
#include <vector>

namespace motion {
struct Target {
    NSString *label, *value;
    CGRect frame;
    UIAccessibilityTraits traits;
};
struct Panel {
    Model model;
    UITextField *keyboard = nil;
    NSMutableArray<id<MTLTexture>> *badges = nil;
    std::vector<Target> targets;
    float zoom = 1;
    CGRect viewport = CGRectZero;
    int slot = 0, adjustment = 0;
    NSMutableDictionary *draft = nil;
    char query[96]{};
    bool showLog = false, resetList = true, showDefault = true;
    std::vector<const autoplay::book::Opening *> matches;
    double nextRead = 0, messageEnd = 0;
    NSString *status = nil, *clock = nil, *timing = nil;
    NSString *message = nil, *adjustLabel = nil;

    void render(CGRect safe);
    void act(Action action);
    void notify(NSString *text);
    void pages(int tab);
    void play();
    void gestures();
    void engines();
    void board();
    void stats();
    void tools();
    void book();
    int slider(NSString *title, NSString *value, int current, int low, int high);
};
}
