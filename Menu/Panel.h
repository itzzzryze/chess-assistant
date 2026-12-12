#pragma once
#include "Animation.h"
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
    ImFont *body = nullptr, *bold = nullptr;
    ImDrawList *draw = nullptr;
    Tab tab = Tab::Play;
    int slot = 0;
    NSMutableDictionary *draft = nil;
    NSString *search = @"", *message = nil;
    UITextField *keyboard = nil;
    NSMutableArray<id<MTLTexture>> *badges = nil;
    std::vector<Target> targets;
    ImRect bounds, content;
    float y = 0, x = 0, width = 0, groupTop = 0;
    NSString *caption = nil;
    float scroll = 0, limit = 0, speed = 0, direction = 1;
    double pageStart = -1, messageEnd = 0;
    bool closing = false, scrolling = false;
    double nextGameRead = 0, nextClockRead = 0;
    NSString *status = nil, *clock = nil, *timing = nil;
    NSString *firstOpening = nil;
    bool changedPage = false;
    float visibility = 0;
    anim::Track fade;
    int adjustment = 0;
    NSString *adjustLabel = nil;

    void render(CGRect safe);
    void go(Tab to);
    void close();
    void back();
    void resetScroll();
    void act(Action action);
    void notify(NSString *text);
    void pages();
    void play();
    void engines();
    void board();
    void stats();
    void tools();
    void appearance();
    void book();
    void begin(NSString *title);
    void end();
    void note(NSString *value, bool emphasis = false);
    void metric(NSString *key, NSString *value, int grade = -1);
    void text(NSString *s, ImVec2 pos, ImVec4 color, bool strong = false, float size = 14, float align = 0);
    bool hit(NSString *key, ImRect r, NSString *value = nil, UIAccessibilityTraits traits = UIAccessibilityTraitButton);
    bool check(NSString *title, bool on);
    bool button(NSString *title, bool primary = false, bool enabled = true, int column = -1);
    int segment(NSString *key, NSArray<NSString *> *names, int selected);
    int slider(NSString *title, NSString *value, int current, int low, int high);
    void header();
    void drawTab(NSString *name, int index, float left, float right);
    void searchBar();
};
}
