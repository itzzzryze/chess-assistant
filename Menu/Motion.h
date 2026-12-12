#pragma once
#import <MetalKit/MetalKit.h>
#import "../AutoPlay/AutoPlayer.h"
#import "../AutoPlay/BoardHUD.h"

namespace motion {
enum class Tab { Play, Engine, Board, Stats, Tools, Book, Log, Credits };
enum class Action { Appearance, Save, Analysis, Opponent, Display, Quality, Power, Review, CopyFEN, CopyPGN, Preset };
struct Settings {
    int accent = 0;
    bool reduceMotion = false;
    bool enabled = true, maia = false, opponent = false, opponentMaia = false;
    bool percent = false, bar = true, labels = true, outline = true, colors = true, grades = true;
    int elo = 800, arrows = 1, predictions = 1, thickness = 2;
    float arrowAlpha = .7f, labelAlpha = 1, buttonAlpha = 1;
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
