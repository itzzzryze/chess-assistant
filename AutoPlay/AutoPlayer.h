#pragma once
#import <UIKit/UIKit.h>
#include "Tempo.h"

@interface CHAutoOptions : NSObject
@property(nonatomic) BOOL enabled;
@property(nonatomic) BOOL autoNewGame;
@property(nonatomic) BOOL safePremoves;
@property(nonatomic) NSInteger reviewRating; // zero follows the engine setting
@property(nonatomic) autoplay::Pace pace;
@property(nonatomic) autoplay::Input input;
@property(nonatomic) autoplay::ClockSide clockSide;
@property(nonatomic) NSInteger hurrySeconds;
@property(nonatomic) BOOL requireClock;
@property(nonatomic) double fixedDelay;
@property(nonatomic) double typicalTime;
@property(nonatomic) NSInteger openingMoves;
@property(nonatomic) NSInteger preferredOpening;
@property(nonatomic, copy) NSDictionary<NSString *, NSString *> *repertoire;
@property(nonatomic) BOOL adaptOpenings;
@property(nonatomic) BOOL hideOpeningHints;
@property(nonatomic) BOOL forcedOnly;
@property(nonatomic) BOOL showCountdown;
@property(nonatomic) BOOL jitterEnabled;
@property(nonatomic) double jitter;
@property(nonatomic) BOOL alternateEnabled;
@property(nonatomic) NSInteger alternatePercent;
- (void)load:(NSUserDefaults *)defaults;
- (void)save:(NSUserDefaults *)defaults;
@end

// Owned by the main thread. The app supplies position observations, engine
// suggestions and its existing pause/visibility checks. This class never
// touches a board based on a suggestion alone.
@interface CHAutoPlayer : NSObject
@property(nonatomic, readonly) CHAutoOptions *options;
@property(nonatomic, copy) BOOL (^validBoard)(UIView *, NSInteger, BOOL, NSString *);
@property(nonatomic, copy) BOOL (^validPremoveBoard)(UIView *, NSInteger, BOOL, NSString *);
@property(nonatomic, copy) void (^trace)(NSString *);
@property(nonatomic, copy) void (^notice)(NSString *);
@property(nonatomic, copy) void (^countdown)(double fraction, NSInteger seconds);
@property(nonatomic, copy) BOOL (^refreshPosition)(void);
@property(nonatomic, copy) void (^awaitingBoard)(void);
@property(nonatomic, copy) int (^practiceRating)(void);

@property(nonatomic, readonly) NSString *status;
@property(nonatomic, readonly) NSString *lastMove;
@property(nonatomic, readonly) NSString *clockText;
@property(nonatomic, readonly) NSString *timingPreview;
@property(nonatomic, readonly) BOOL canPlayOnce;
@property(nonatomic, readonly) BOOL canSkip;
@property(nonatomic, readonly) BOOL canTakeOver;
@property(nonatomic, readonly) BOOL prefersDrag;
@property(nonatomic, readonly) BOOL skipped;
@property(nonatomic, readonly) BOOL inOpening;
@property(nonatomic, readonly) BOOL hidingHints;
@property(nonatomic, readonly) NSInteger completed;
@property(nonatomic, readonly) int searchLimitMs;

- (void)observe:(NSString *)fen board:(UIView *)board player:(NSInteger)player
        flipped:(BOOL)flipped fresh:(BOOL)fresh;
@property(nonatomic, readonly) BOOL playingBlack;
@property(nonatomic, readonly) NSString *bookMove;
@property(nonatomic, readonly) BOOL hasPreparedPremoves;
@property(nonatomic, readonly) BOOL draggingPiece;
@property(nonatomic, readonly) NSString *preparedText;
@property(nonatomic, readonly) NSString *premove;
@property(nonatomic, copy) void (^preparedChanged)(void);
- (void)preparePremoves;
- (BOOL)offerPremove:(NSString *)fen board:(UIView *)board;
- (BOOL)offerOpening:(NSString *)fen board:(UIView *)board;
- (BOOL)tryOpeningPlan:(NSString *)fen board:(UIView *)board completion:(void (^)(BOOL accepted))completion;
- (void)offer:(NSString *)move alternative:(NSString *)alt fen:(NSString *)fen
        board:(UIView *)board choices:(autoplay::Choices)choices;
- (void)noSuggestion;
- (void)invalidateSuggestion;
- (void)reset;
- (void)waitForBoardSync:(UIView *)board;

- (void)menuOpened;
- (void)menuClosed;
- (void)requestOnce;
- (void)toggleSkip;
- (void)takeOver;
- (void)openingChanged;
- (void)trackContact:(UITouch *)touch;
- (void)manualTouch:(UIView *)view;
- (void)resignActive;
- (void)becomeActive;
- (void)updateIdleTimer:(BOOL)assistantEnabled;
@end
