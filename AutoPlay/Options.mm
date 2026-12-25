#import "AutoPlayer.h"
#import "OpeningChoices.h"

using namespace autoplay;

@implementation CHAutoOptions
- (void)load:(NSUserDefaults *)d {
    const auto number = [d](NSString *key, double fallback, double maximum) {
        if (![d objectForKey:key]) return fallback;
        double v = [d doubleForKey:key];
        return std::isfinite(v) ? std::clamp(v, 0.0, maximum) : fallback;
    };
    _enabled = [d boolForKey:@"ChessAssist_AutoPlay"];
    _autoNewGame = [d boolForKey:@"ChessAssist_AutoNewGame"];
    _reviewRating = NSInteger(number(@"ChessAssist_ReviewRating", 0, 2900));
    if (_reviewRating < 600) _reviewRating = 0;
    _safePremoves = [d boolForKey:@"ChessAssist_APSafePremoves"];
    // Keep an existing user's fixed-delay setup. New configurations start at
    // five seconds per typical decision, with manual openings opt-in.
    const bool legacy = [d objectForKey:@"ChessAssist_AutoPlayDelay"] != nil;
    _pace = number(@"ChessAssist_APNatural", legacy ? 0 : 1, 1) ? Pace::Natural : Pace::Fixed;
    _input = Input(int(number(@"ChessAssist_APInput", 0, 2)));
    _clockSide = ClockSide(int(number(@"ChessAssist_APClock", 0, 3)));
    _requireClock = [d boolForKey:@"ChessAssist_APRequireClock"];
    _hurrySeconds = 5;
    for (int seconds : HurrySeconds)
        if (seconds == [d integerForKey:@"ChessAssist_APHurry"]) _hurrySeconds = seconds;
    _fixedDelay = number(@"ChessAssist_AutoPlayDelay", 0.2, MaxThink);
    _typicalTime = number(@"ChessAssist_APTypical", 5, MaxThink);
    _openingMoves = NSInteger(number(@"ChessAssist_APOpening", 0, 40));
    _preferredOpening = _openingMoves ?: MAX(1, NSInteger(number(@"ChessAssist_APPreferredOpening", 5, 40)));
    NSDictionary *saved = [d dictionaryForKey:@"ChessAssist_APRepertoire"];
    NSMutableDictionary *valid = [NSMutableDictionary dictionary];
    for (int i = 0; i < int(book::Slot::Unknown); ++i) {
        auto slot = book::Slot(i);
        if (const auto *opening = CHOpening(saved, slot)) valid[CHOpeningKey(slot)] = @(opening->id);
    }
    self.repertoire = valid;
    _adaptOpenings = ![d objectForKey:@"ChessAssist_APAdaptOpenings"] ||
                     [d boolForKey:@"ChessAssist_APAdaptOpenings"];
    _hideOpeningHints = [d boolForKey:@"ChessAssist_APHideOpeningHints"];
    _forcedOnly = [d boolForKey:@"ChessAssist_APForced"];
    _showCountdown = number(@"ChessAssist_APCountdown", 1, 1) != 0;
    _jitterEnabled = [d boolForKey:@"ChessAssist_AutoPlayJitterEnabled"];
    _jitter = number(@"ChessAssist_AutoPlayJitterRange", 1, 2);
    _alternateEnabled = [d boolForKey:@"ChessAssist_AutoPlaySecondBest"];
    _alternatePercent = NSInteger(number(@"ChessAssist_AutoPlaySecondBestPct", 10, 50));
}

- (void)save:(NSUserDefaults *)d {
    [d setBool:_enabled forKey:@"ChessAssist_AutoPlay"];
    [d setBool:_autoNewGame forKey:@"ChessAssist_AutoNewGame"];
    [d setInteger:_reviewRating forKey:@"ChessAssist_ReviewRating"];
    [d setBool:_safePremoves forKey:@"ChessAssist_APSafePremoves"];
    [d setBool:_pace == Pace::Natural forKey:@"ChessAssist_APNatural"];
    [d setInteger:NSInteger(_input) forKey:@"ChessAssist_APInput"];
    [d setInteger:NSInteger(_clockSide) forKey:@"ChessAssist_APClock"];
    [d setBool:_requireClock forKey:@"ChessAssist_APRequireClock"];
    [d setInteger:_hurrySeconds forKey:@"ChessAssist_APHurry"];
    [d setDouble:_fixedDelay forKey:@"ChessAssist_AutoPlayDelay"];
    [d setDouble:_typicalTime forKey:@"ChessAssist_APTypical"];
    [d setInteger:_openingMoves forKey:@"ChessAssist_APOpening"];
    [d setInteger:_preferredOpening forKey:@"ChessAssist_APPreferredOpening"];
    [d setObject:_repertoire forKey:@"ChessAssist_APRepertoire"];
    [d setBool:_adaptOpenings forKey:@"ChessAssist_APAdaptOpenings"];
    [d setBool:_hideOpeningHints forKey:@"ChessAssist_APHideOpeningHints"];
    [d setBool:_forcedOnly forKey:@"ChessAssist_APForced"];
    [d setBool:_showCountdown forKey:@"ChessAssist_APCountdown"];
    [d setBool:_jitterEnabled forKey:@"ChessAssist_AutoPlayJitterEnabled"];
    [d setDouble:_jitter forKey:@"ChessAssist_AutoPlayJitterRange"];
    [d setBool:_alternateEnabled forKey:@"ChessAssist_AutoPlaySecondBest"];
    [d setInteger:_alternatePercent forKey:@"ChessAssist_AutoPlaySecondBestPct"];
}
@end
