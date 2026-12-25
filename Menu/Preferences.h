#pragma once
#import "Motion.h"

namespace motion {
inline NSString *const captureKey = @"ChessAssist_CapturePrivacy";
// Retain the three original defaults keys. Previously, predictions shared
// the player's levels and several indicators depended on the button.
struct OpacityField {
    NSString *__unsafe_unretained key;
    float OverlayOpacity::*level;
    float OverlayOpacity::*legacy = nullptr;
};
inline constexpr OpacityField opacityFields[] = {
    {@"ChessAssist_ArrowAlpha", &OverlayOpacity::arrows},
    {@"ChessAssist_EvalLabelAlpha", &OverlayOpacity::labels},
    {@"ChessAssist_ButtonAlpha", &OverlayOpacity::button},
    {@"ChessAssist_MasterAlpha", &OverlayOpacity::master},
    {@"ChessAssist_OpponentArrowAlpha", &OverlayOpacity::opponentArrows, &OverlayOpacity::arrows},
    {@"ChessAssist_OpponentLabelAlpha", &OverlayOpacity::opponentLabels, &OverlayOpacity::labels},
    {@"ChessAssist_BarAlpha", &OverlayOpacity::bar},
    {@"ChessAssist_GradeAlpha", &OverlayOpacity::grade},
    {@"ChessAssist_ResultAlpha", &OverlayOpacity::result, &OverlayOpacity::button},
    {@"ChessAssist_PremoveAlpha", &OverlayOpacity::premove, &OverlayOpacity::button},
    {@"ChessAssist_RingAlpha", &OverlayOpacity::ring, &OverlayOpacity::button},
    {@"ChessAssist_QueueAlpha", &OverlayOpacity::queue},
    {@"ChessAssist_NoticeAlpha", &OverlayOpacity::notices}
};
inline void storeOpacity(NSUserDefaults *d, const OverlayOpacity& levels) {
    for (auto& f : opacityFields) [d setFloat:OverlayOpacity::clamp(levels.*f.level) forKey:f.key];
    [d setBool:levels.hidden forKey:@"ChessAssist_HideOverlays"];
}
inline OverlayOpacity loadOpacity(NSUserDefaults *d) {
    OverlayOpacity levels;
    for (auto& f : opacityFields) {
        if ([d objectForKey:f.key]) levels.*f.level = OverlayOpacity::clamp([d floatForKey:f.key]);
        else if (f.legacy) levels.*f.level = levels.*f.legacy;
    }
    levels.hidden = [d boolForKey:@"ChessAssist_HideOverlays"];
    return levels;
}

inline void storeAppearance(NSUserDefaults *d, const Settings& s) {
    [d setObject:@[@(s.accent[0]),@(s.accent[1]),@(s.accent[2]),@(s.accent[3])] forKey:@"ChessAssist_MenuRGB"];
    [d setBool:s.search forKey:@"ChessAssist_MenuSearch"];
    [d setInteger:s.scale forKey:@"ChessAssist_MenuScale"];
    [d setBool:s.reduceMotion forKey:@"ChessAssist_MenuReduceMotion"];
    [d setObject:@[NSStringFromCGRect(s.layout[0]),NSStringFromCGRect(s.layout[1])] forKey:@"ChessAssist_MenuLayout"];
}

inline void loadAppearance(NSUserDefaults *d, Settings& s) {
    NSArray *rgb=[d arrayForKey:@"ChessAssist_MenuRGB"];
    if (rgb.count==3 || rgb.count==4)
        for (NSUInteger i=0;i<rgb.count;i++) s.accent[i]=[rgb[i] floatValue];
    s.search=[d boolForKey:@"ChessAssist_MenuSearch"];
    NSInteger scale=[d integerForKey:@"ChessAssist_MenuScale"];
    s.scale=[d objectForKey:@"ChessAssist_MenuScale"] && scale>=0 && scale<6 ? int(scale) : 1;
    s.reduceMotion=[d boolForKey:@"ChessAssist_MenuReduceMotion"];
    NSArray *frames=[d arrayForKey:@"ChessAssist_MenuLayout"];
    if (frames.count==2) for (int i=0;i<2;i++) {
        if (![frames[i] isKindOfClass:NSString.class]) continue;
        CGRect f=CGRectFromString(frames[i]);
        if (f.origin.x>=0 && f.origin.y>=0 && f.size.width>0 && f.size.height>0 &&
            CGRectGetMaxX(f)<=1.00001 && CGRectGetMaxY(f)<=1.00001) s.layout[i]=f;
    }
}

// Keep the manual snapshot separate from the live preferences, which continue
// to autosave. Exclude host settings and first-launch acknowledgements.
inline bool menuPreference(NSString *key) {
    return [key hasPrefix:@"ChessAssist_"] && ![key hasPrefix:@"ChessAssist_CreditShown"];
}
inline void saveGlobal(NSUserDefaults *d) {
    NSDictionary *live=d.dictionaryRepresentation;
    NSMutableDictionary *snapshot=[NSMutableDictionary dictionary];
    for (NSString *key in live) if (menuPreference(key)) snapshot[key]=live[key];
    [d setObject:snapshot forKey:@"ChessAssistant.GlobalConfig.v1"];
}
inline bool restoreGlobal(NSUserDefaults *d) {
    NSDictionary *snapshot=[d dictionaryForKey:@"ChessAssistant.GlobalConfig.v1"];
    if (!snapshot.count) return false;
    // Restoring an older snapshot must not retain a newer master mute.
    if (!snapshot[captureKey]) [d removeObjectForKey:captureKey];
    for (auto& f : opacityFields) if (!snapshot[f.key]) [d removeObjectForKey:f.key];
    if (!snapshot[@"ChessAssist_HideOverlays"]) [d removeObjectForKey:@"ChessAssist_HideOverlays"];
    if (!snapshot[@"ChessAssist_APAdaptOpenings"]) [d removeObjectForKey:@"ChessAssist_APAdaptOpenings"];
    for (NSString *key in snapshot) if (menuPreference(key)) [d setObject:snapshot[key] forKey:key];
    return true;
}
}
