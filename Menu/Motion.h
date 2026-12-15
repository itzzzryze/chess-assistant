#pragma once
#include "OverlayOpacity.h"
#import <MetalKit/MetalKit.h>
#import "../AutoPlay/AutoPlayer.h"
#import "../AutoPlay/BoardHUD.h"

namespace motion {
enum class Tab { Play, Credits };
enum class Action { Appearance, SaveGlobal, RestoreGlobal, Save, Analysis, Opponent, Display, Quality, Power, Review, CopyFEN, CopyPGN, Preset };
struct Settings {
    float accent[4] = {240.f/255,110.f/255,30.f/255,1};
    int scale = 1;
    CGRect layout[2]{};
    bool search = false;
    bool reduceMotion = false;
    bool enabled = true, maia = false, opponent = false, opponentMaia = false;
    bool percent = false, bar = true, labels = true, outline = true, colors = true, grades = true;
    int elo = 800, arrows = 1, predictions = 1, thickness = 2;
    bool capturePrivacy = false;
    OverlayOpacity opacity;
};
struct Game {
    int side = -1, depth = 0, count = 0, totals[Q_COUNT]{};
    double accuracy = 0;
    NSString *opening = nil, *lastGrade = nil;
};
struct Model {
    Settings settings;
    Game game;
    CHAutoPlayer *player = nil;
    NSMutableArray<NSString *> *log = nil;
    void (^readGame)(Game&) = nil;
    NSString *(^perform)(Action, Settings&) = nil;
    void (^dismiss)() = nil;
};
}

// The host keeps ownership of board state, preferences and the floating button.
@interface CHMotionMenu : MTKView
- (instancetype)initWithFrame:(CGRect)frame model:(const motion::Model&)model tab:(motion::Tab)tab;
- (void)closeMenu;
@end
