#pragma once
#import "Motion.h"

namespace motion {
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
    for (NSString *key in snapshot) if (menuPreference(key)) [d setObject:snapshot[key] forKey:key];
    return true;
}
}
